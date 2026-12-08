import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { createContext, runInContext } from 'node:vm'

const bundlePath = new URL('../../../apps/android/app/src/main/assets/script/music-sdk-bundle.js', import.meta.url)
const bundle = readFileSync(bundlePath, 'utf8')

const linuxEndpoint = '/api/linux/forward'
const webEndpoint = '/weapi/v3/playlist/detail'
const trackEndpoint = '/weapi/v3/song/detail'
const tracks = [1, 2].map(id => ({
  id, name: `Track ${id}`, ar: [{ name: 'Artist' }], al: { id: 10, name: 'Album' }, dt: 1000,
}))
const privileges = tracks.map(({ id }) => ({ id, maxbr: 128000 }))
const playlist = {
  name: 'Playlist', creator: { nickname: 'Owner' }, trackIds: tracks.map(({ id }) => ({ id })),
}
const trackIds = ['wy_1', 'wy_2']
const ok = body => ({ statusCode: 200, body: { code: 200, ...body } })
const complete = ok({ playlist: { ...playlist, tracks }, privileges })

async function requestPlaylist(responses) {
  const requests = []
  const context = createContext({
    console: { warn() {} },
    setTimeout,
    clearTimeout,
    __sdk_btoa: btoa,
    __sdk_atob: atob,
    __sdk_aes_encrypt: () => btoa('mock'),
    __sdk_rsa_encrypt: () => btoa('mock'),
    __sdk_http(id, payload) {
      const request = JSON.parse(payload)
      requests.push(new URL(request.url).pathname)
      assert.equal(request.timeout, 8000)
      const response = responses[requests.length - 1]
      assert.notEqual(response, undefined, 'unexpected SDK request')
      if (response instanceof Error) context.__sdk_http_reject(id, response.message)
      else context.__sdk_http_resolve(id, JSON.stringify(response))
    },
  })
  runInContext(bundle, context, { filename: 'music-sdk-bundle.js', displayErrors: false })
  const result = await new Promise((resolve, reject) => {
    context.__sdk_task_resolve = (_, json) => resolve(JSON.parse(json))
    context.__sdk_task_reject = (_, message) => reject(new Error(message))
    context.__sdk_dispatch('test', 'getSongListDetail', JSON.stringify({ source: 'wy', id: '123', page: 1 }))
  })
  return { requests, result }
}

const cases = [
  ['successful primary response', [complete], [linuxEndpoint], trackIds],
  ['HTTP failure falls back to web playlist detail', [{ statusCode: 503 }, complete], [linuxEndpoint, webEndpoint], trackIds],
  ['timeout falls back and resolves track IDs', [new Error('timeout'), ok({ playlist }), ok({ songs: tracks, privileges })],
    [linuxEndpoint, webEndpoint, trackEndpoint], trackIds],
  ['valid empty playlist stays empty', [ok({ playlist: { ...playlist, trackIds: [] } })], [linuxEndpoint], []],
]

for (const [name, responses, endpoints, ids] of cases) {
  test(name, async () => {
    const { requests, result } = await requestPlaylist(responses)
    assert.deepEqual(requests, endpoints)
    assert.equal(result.info.name, 'Playlist')
    assert.equal(result.total, ids.length)
    assert.deepEqual(result.list.map(track => track.id), ids)
  })
}
