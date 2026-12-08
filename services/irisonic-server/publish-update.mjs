import { createHash, randomUUID } from 'node:crypto';
import { constants, createReadStream } from 'node:fs';
import { copyFile, link, lstat, mkdir, readFile, stat, unlink, writeFile } from 'node:fs/promises';
import { basename, join } from 'node:path';

const architectures = {
  android: ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86', 'universal'],
  windows: ['x86_64'],
};
const maxPackageBytes = 1024 ** 3;
const maxNotesBytes = 64 * 1024;

async function sha256(path) {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(path)) hash.update(chunk);
  return hash.digest('hex');
}

function validVersion(version) {
  if (!version || version.length > 128) return false;
  const match = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$/.exec(version);
  return match?.[0] === version && !match[4]?.split('.').some(id => /^0\d+$/.test(id));
}

function parsePackages(platform, inputs) {
  const extension = platform === 'android' ? '.apk' : '.exe';
  const seen = new Set();
  return inputs.map(input => {
    const separator = input.indexOf('=');
    const arch = input.slice(0, separator);
    const source = input.slice(separator + 1);
    const filename = basename(source);
    if (separator < 1 || !architectures[platform].includes(arch) || seen.has(arch) ||
        filename.length > 128 || !/^[0-9A-Za-z][0-9A-Za-z._-]*$/.test(filename) ||
        !filename.endsWith(extension) || /^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])$/i.test(filename.split('.')[0])) {
      throw new Error(`Invalid package argument: ${input}`);
    }
    seen.add(arch);
    return { arch, source, filename };
  });
}

async function installWithoutOverwrite(temporary, target, sameContents) {
  try {
    await link(temporary, target);
  } catch (error) {
    if (error.code !== 'EEXIST') throw error;
    if (!(await lstat(target)).isFile() || !(await sameContents())) {
      throw new Error(`Staged name already contains different bytes: ${target}`);
    }
  }
}

async function stagePackage(directory, { arch, source, filename }) {
  const info = await stat(source);
  if (!info.isFile() || !info.size || info.size > maxPackageBytes) {
    throw new Error(`Invalid package: ${source}`);
  }
  const temporary = join(directory, `.${randomUUID()}.tmp`);
  await copyFile(source, temporary, constants.COPYFILE_EXCL);
  try {
    const { size } = await stat(temporary);
    if (!size || size > maxPackageBytes) throw new Error(`Invalid package size: ${source}`);
    const checksum = await sha256(temporary);
    const target = join(directory, filename);
    await installWithoutOverwrite(temporary, target, async () =>
      (await stat(target)).size === size && (await sha256(target)) === checksum);
    return { arch, filename, size, sha256: checksum };
  } finally {
    await unlink(temporary);
  }
}

async function stage(argv) {
  const [dataDir, platform, version, code, notesPath, ...inputs] = argv;
  if (!(platform === 'android' || platform === 'windows') || !dataDir || !validVersion(version) ||
      !/^[1-9]\d*$/.test(code ?? '') || !Number.isSafeInteger(Number(code)) || !notesPath || !inputs.length) {
    throw new Error('Usage: node publish-update.mjs DATA_DIR android|windows VERSION VERSION_CODE NOTES_FILE ARCH=PACKAGE [...]');
  }
  const specs = parsePackages(platform, inputs);
  const notes = await readFile(notesPath, 'utf8');
  if (Buffer.byteLength(notes) > maxNotesBytes) throw new Error('Release notes exceed 64 KiB');
  const root = join(dataDir, 'updates', platform);
  const directory = join(root, 'packages');
  const staged = join(root, 'staged');
  await mkdir(directory, { recursive: true });
  await mkdir(staged, { recursive: true });
  const packages = [];
  for (const spec of specs) packages.push(await stagePackage(directory, spec));

  const manifest = { version, version_code: Number(code), notes, packages };
  const contents = Buffer.from(`${JSON.stringify(manifest, null, 2)}\n`);
  const temporary = join(staged, `.${randomUUID()}.tmp`);
  const target = join(staged, `${version}.json`);
  await writeFile(temporary, contents, { flag: 'wx' });
  try {
    await installWithoutOverwrite(temporary, target, async () => (await readFile(target)).equals(contents));
  } finally {
    await unlink(temporary);
  }
  console.log(`Staged ${platform} ${version}: ${target}`);
  console.log('The active release was not changed. Open the admin updates page, import this manifest, and publish it.');
}

stage(process.argv.slice(2)).catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
