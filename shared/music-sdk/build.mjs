import { execFileSync } from 'node:child_process'
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, symlinkSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const repoRoot = path.resolve(__dirname, '../..')
const nodeModules = existsSync(path.join(__dirname, 'node_modules'))
  ? path.join(__dirname, 'node_modules')
  : path.join(repoRoot, 'node_modules')

const outArgIndex = process.argv.indexOf('--out')
const outFile = outArgIndex !== -1 && process.argv[outArgIndex + 1]
  ? path.resolve(process.cwd(), process.argv[outArgIndex + 1])
  : path.resolve(repoRoot, 'apps/android/app/src/main/assets/script/music-sdk-bundle.js')
const outDir = path.dirname(outFile)
const require = createRequire(import.meta.url)

if (!existsSync(nodeModules)) {
  throw new Error(`SDK bundling requires installed dependencies in ${nodeModules} (run "npm install" in shared/music-sdk)`)
}

const stageDir = mkdtempSync(path.join(tmpdir(), 'irisonic-sdk-stage-'))
try {
  stageSources(stageDir)
  mkdirSync(outDir, { recursive: true })
  bundle(stageDir)
  if (readFileSync(outFile, 'utf8').includes('RegExp.$1')) {
    throw new Error('SDK bundle contains unsupported QuickJS RegExp captures')
  }
} finally {
  rmSync(stageDir, { recursive: true, force: true })
}
console.log(`Built ${outFile} (${(statSync(outFile).size / 1024).toFixed(1)} KB)`)

function stageSources(stageDir) {
  mkdirSync(path.join(stageDir, 'src'), { recursive: true })
  for (const file of ['musicSdk', 'simplify-chinese-main', 'index.ts', 'common.ts', 'message.ts']) {
    cpSync(path.join(__dirname, 'src', file), path.join(stageDir, 'src', file), { recursive: true })
  }
  cpSync(path.join(__dirname, 'shims/request.js'), path.join(stageDir, 'src/request.js'))
  for (const file of ['polyfills.js', 'entry.js']) {
    cpSync(path.join(__dirname, file), path.join(stageDir, file))
  }
  symlinkSync(nodeModules, path.join(stageDir, 'node_modules'), 'junction')

  patch(stageDir, 'src/request.js', '../src/musicSdk/options', './musicSdk/options')

  // Keep the weapi key exactly 16 ASCII bytes even when random numbers stringify in scientific notation.
  patch(stageDir, 'src/musicSdk/wy/utils/crypto.js',
    'const secretKey = String(Math.random()).substring(2, 18)',
    "const secretKey = Array.from({ length: 16 }, () => 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'[Math.floor(Math.random() * 62)]).join('')",
  )
  patch(stageDir, 'src/musicSdk/wy/songList.js',
    /getHotTag\(tryNum = 0\) \{[\s\S]*?return this\.getTag\(\+\+tryNum\)/,
    (match) => match.replace('return this.getTag(++tryNum)', 'return this.getHotTag(++tryNum)'),
  )

  const migu = 'src/musicSdk/mg/musicInfo.js'
  patch(stageDir, migu, 'await Promise.all(createGetMusicInfosTask(copyrightIds))',
    'await createGetMusicInfosTask(copyrightIds)', false)

  // QuickJS does not expose legacy RegExp capture properties. Keep the match arrays instead.
  patch(stageDir, 'src/musicSdk/kw/lyric.js', 'let time = RegExp.$1', 'let time = result[1]')
  patch(stageDir, migu, 'const intervalTest = /(\\d\\d:\\d\\d)$/.test(item.length)',
    'const intervalTest = /(\\d\\d:\\d\\d)$/.exec(item.length)')
  patch(stageDir, migu, 'interval: intervalTest ? RegExp.$1 : null', 'interval: intervalTest ? intervalTest[1] : null')
}

function patch(stageDir, file, pattern, replacement, required = true) {
  const stagedFile = path.join(stageDir, file)
  const original = readFileSync(stagedFile, 'utf8')
  const patched = original.replace(pattern, replacement)
  if (patched !== original) writeFileSync(stagedFile, patched)
  else if (required) throw new Error(`Failed to patch ${pattern} in staged ${file}`)
}

function bundle(stageDir) {
  const entry = path.join(stageDir, 'entry.js')
  const alias = {
    '@/utils/nativeModules/crypto': path.join(__dirname, 'shims/native-crypto.js'),
    '@/store/setting/state': path.join(__dirname, 'shims/setting-state.js'),
    '@/utils/request': path.join(stageDir, 'src/request.js'),
    '@/utils/simplify-chinese-main': path.join(stageDir, 'src/simplify-chinese-main'),
    'react-native-quick-md5': path.join(__dirname, 'shims/quick-md5.js'),
    'react-native-quick-base64': path.join(__dirname, 'shims/quick-base64.js'),
  }
  let esbuildPath
  try {
    esbuildPath = require.resolve('esbuild', { paths: [__dirname, repoRoot] })
  } catch (error) {
    if (error.code !== 'MODULE_NOT_FOUND') throw error
  }
  // Use the local package directly on Windows, where .bin/esbuild.cmd requires a shell.
  if (esbuildPath) {
    require(esbuildPath).buildSync({
      absWorkingDir: stageDir, entryPoints: [entry], outfile: outFile, alias,
      bundle: true, format: 'iife', target: 'es2020', platform: 'browser', minify: true, logLevel: 'info',
    })
    return
  }
  execFileSync('esbuild', [entry, '--bundle', '--format=iife', '--target=es2020', '--platform=browser', '--minify',
    `--outfile=${outFile}`, ...Object.entries(alias).map(([name, target]) => `--alias:${name}=${target}`),
  ], { cwd: stageDir, stdio: 'inherit' })
}
