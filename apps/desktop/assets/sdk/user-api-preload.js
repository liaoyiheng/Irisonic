'use strict'

const installScriptPolyfills = () => {
  const define = (target, name, value) => Object.defineProperty(target, name, { value, configurable: true, writable: true })
  if (typeof globalThis.AggregateError !== 'function') {
    globalThis.AggregateError = class AggregateError extends Error {
      constructor(errors, message) {
        super(message)
        define(this, 'errors', [...errors])
      }
    }
    define(globalThis.AggregateError.prototype, 'name', 'AggregateError')
  }
  if (typeof Promise.any !== 'function') define(Promise, 'any', function any(iterable) {
    return new this((resolve, reject) => {
      const promiseResolve = this.resolve
      if (typeof promiseResolve !== 'function') throw new TypeError('Promise.resolve is not callable')
      const errors = []
      let remaining = 1
      let index = 0
      const rejectIfDone = () => {
        if (--remaining === 0) reject(new AggregateError(errors, 'All promises were rejected'))
      }
      for (const value of iterable) {
        const position = index++
        let rejected = false
        remaining++
        promiseResolve.call(this, value).then(resolve, (reason) => {
          if (rejected) return
          rejected = true
          errors[position] = reason
          rejectIfDone()
        })
      }
      rejectIfDone()
    })
  })
  if (typeof String.prototype.replaceAll !== 'function') define(String.prototype, 'replaceAll', function replaceAll(search, replacement) {
    if (this == null) throw new TypeError('Invalid receiver')
    if (search != null) {
      const isRegExp = search[Symbol.match] ?? (search instanceof RegExp)
      if (isRegExp && !`${search.flags}`.includes('g')) throw new TypeError('RegExp must be global')
      const replace = search[Symbol.replace]
      if (replace != null) return replace.call(search, this, replacement)
    }
    const input = `${this}`
    const pattern = `${search}`.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
    return input.replace(new RegExp(pattern, 'g'), replacement)
  })

  const elementAt = (value, length, index) => {
    const offset = Math.trunc(+index || 0)
    const position = offset < 0 ? length + offset : offset
    return position < 0 || position >= length ? undefined : value[position]
  }
  if (typeof Array.prototype.at !== 'function') define(Array.prototype, 'at', function at(index) {
    if (this == null) throw new TypeError('Invalid receiver')
    return elementAt(this, Math.min(Math.max(Math.trunc(+this.length || 0), 0), Number.MAX_SAFE_INTEGER), index)
  })
  if (typeof String.prototype.at !== 'function') define(String.prototype, 'at', function at(index) {
    if (this == null) throw new TypeError('Invalid receiver')
    const value = `${this}`
    return elementAt(value, value.length, index)
  })
  const typedArray = Object.getPrototypeOf(Uint8Array.prototype)
  if (typeof typedArray.at !== 'function') define(typedArray, 'at', function at(index) {
    typedArray.values.call(this)
    return elementAt(this, Object.getOwnPropertyDescriptor(typedArray, 'length').get.call(this), index)
  })
  if (typeof Object.hasOwn !== 'function') define(Object, 'hasOwn', (obj, key) => Object.prototype.hasOwnProperty.call(obj, key))
  if (typeof globalThis.queueMicrotask !== 'function') globalThis.queueMicrotask = (callback) => {
    if (typeof callback !== 'function') throw new TypeError('Callback must be a function')
    Promise.resolve().then(callback)
  }

  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
  const invalidBase64 = () => {
    const error = new Error('Invalid Base64 input')
    define(error, 'name', 'InvalidCharacterError')
    return error
  }
  if (typeof globalThis.btoa !== 'function') globalThis.btoa = (value) => {
    const input = `${value}`
    if (/[^\x00-\xff]/.test(input)) throw invalidBase64()
    let output = ''
    for (let i = 0; i < input.length; i += 3) {
      const bits = (input.charCodeAt(i) << 16) | (input.charCodeAt(i + 1) << 8) | input.charCodeAt(i + 2)
      output += alphabet[bits >> 18] + alphabet[(bits >> 12) & 63]
      output += i + 1 < input.length ? alphabet[(bits >> 6) & 63] : '='
      output += i + 2 < input.length ? alphabet[bits & 63] : '='
    }
    return output
  }
  if (typeof globalThis.atob !== 'function') globalThis.atob = (value) => {
    let input = `${value}`.replace(/[\t\n\f\r ]/g, '')
    if (input.length % 4 === 0) input = input.replace(/={1,2}$/, '')
    if (input.length % 4 === 1 || /[^a-z\d+/]/i.test(input)) throw invalidBase64()
    let output = ''
    let bits = 0
    let count = 0
    for (const digit of input) {
      bits = (bits << 6) | alphabet.indexOf(digit)
      count += 6
      if (count < 8) continue
      count -= 8
      output += String.fromCharCode((bits >> count) & 255)
    }
    return output
  }
}

const toUSV = (value) => `${value}`.replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\uD800-\uDFFF]/g,
  (match) => match.length === 1 ? '�' : match)

const installScriptSearchParams = () => {
  const decode = (value) => value.replace(/\+/g, ' ').replace(/(?:%[\da-f]{2})+/gi, (run) => {
    const escapes = run.match(/%../g)
    let result = ''
    for (let i = 0; i < escapes.length;) {
      const first = parseInt(escapes[i++].slice(1), 16)
      if (first < 0x80) {
        result += String.fromCharCode(first)
        continue
      }
      const width = first >= 0xF0 && first <= 0xF4 ? 4 : first >= 0xE0 && first < 0xF0 ? 3 : first >= 0xC2 && first < 0xE0 ? 2 : 0
      let end = i
      while (width > 0 && end < escapes.length && end < i + width - 1) {
        const byte = parseInt(escapes[end].slice(1), 16)
        const min = end === i && first === 0xE0 ? 0xA0 : end === i && first === 0xF0 ? 0x90 : 0x80
        const max = end === i && first === 0xED ? 0x9F : end === i && first === 0xF4 ? 0x8F : 0xBF
        if (byte < min || byte > max) break
        end++
      }
      result += end - i + 1 === width ? decodeURIComponent(escapes.slice(i - 1, end).join('')) : '�'
      i = end
    }
    return result
  })
  const encode = (value) => encodeURIComponent(value).replace(/%20|[!'()~]/g, (char) =>
    char === '%20' ? '+' : '%' + char.charCodeAt(0).toString(16).toUpperCase())
  const paramsState = new WeakMap()
  if (typeof globalThis.URLSearchParams !== 'function') globalThis.URLSearchParams = class URLSearchParams {
    constructor(init = '') {
      const pairs = []
      if (init != null && (typeof init === 'object' || typeof init === 'function')) {
        for (const pair of init[Symbol.iterator] == null ? Object.entries(init) : init) {
          const items = [...pair]
          if (items.length !== 2) throw new TypeError('Expected a name and value')
          pairs.push(items.map(toUSV))
        }
      } else if (init != null) {
        for (const field of toUSV(init).replace(/^\?/, '').split('&')) {
          if (!field) continue
          const separator = field.indexOf('=')
          pairs.push(separator < 0 ? [decode(field), ''] : [decode(field.slice(0, separator)), decode(field.slice(separator + 1))])
        }
      }
      paramsState.set(this, { pairs, changed: null })
    }
    append(name, value) {
      const state = paramsState.get(this)
      state.pairs.push([toUSV(name), toUSV(value)])
      state.changed?.()
    }
    delete(name) {
      const state = paramsState.get(this)
      name = toUSV(name)
      state.pairs = state.pairs.filter(([key]) => key !== name)
      state.changed?.()
    }
    get(name) { return this.getAll(name)[0] ?? null }
    getAll(name) {
      name = toUSV(name)
      return paramsState.get(this).pairs.filter(([key]) => key === name).map(([, value]) => value)
    }
    has(name) { return this.get(name) !== null }
    set(name, value) {
      name = toUSV(name)
      value = toUSV(value)
      const state = paramsState.get(this)
      const index = state.pairs.findIndex(([key]) => key === name)
      if (index === -1) return this.append(name, value)
      state.pairs[index] = [name, value]
      state.pairs = state.pairs.filter(([key], i) => key !== name || i === index)
      state.changed?.()
    }
    sort() {
      const state = paramsState.get(this)
      state.pairs.sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
      state.changed?.()
    }
    *entries() { for (const pair of paramsState.get(this).pairs) yield [...pair] }
    *keys() { for (const [name] of this) yield name }
    *values() { for (const [, value] of this) yield value }
    [Symbol.iterator]() { return this.entries() }
    forEach(callback, thisArg) { for (const [name, value] of this) callback.call(thisArg, value, name, this) }
    get size() { return paramsState.get(this).pairs.length }
    toString() { return paramsState.get(this).pairs.map(([name, value]) => `${encode(name)}=${encode(value)}`).join('&') }
  }
  return paramsState
}

// Lightweight hierarchical HTTP(S) URL support.
const installScriptUrl = (paramsState) => {
  if (typeof globalThis.URL === 'function') return

  const invalid = () => new TypeError('Invalid URL')
  const clean = (value) => toUSV(value).replace(/[\t\n\r]/g, '').replace(/^[\x00-\x20]+|[\x00-\x20]+$/g, '')
  const escape = (value, pattern) => value.replace(pattern, (char) => char === "'" ? '%27' : encodeURIComponent(char))
  const encodeQuery = (value) => escape(value, /[\x00-\x20"#'<>\x7F-\u{10FFFF}]/gu)
  const absolute = /^(https?):\/\/((?:[^/?#@]*@)?)(\[[\da-f:.]+\]|[^:/?#@\s%<>^|\[\]]+)(?::(\d*))?(?=[/?#]|$)/i
  const parse = (input, base) => {
    const href = clean(input)
    const parts = href.match(/^([^?#]*)(\?[^#]*)?(#[\s\S]*)?$/)
    if (!parts) throw invalid()
    const [, path, query, fragment] = parts
    const pathInput = path.replace(/\\/g, '/')
    const url = pathInput.startsWith('//') && base ? base.protocol + pathInput : pathInput
    const match = absolute.exec(url)
    if (!match && (!base || /^[a-z][a-z0-9+.-]*:/i.test(url) || pathInput.startsWith('//'))) throw invalid()
    const protocol = match ? match[1].toLowerCase() + ':' : base.protocol
    const hostname = match ? match[3].toLowerCase() : base.hostname
    const port = match ? Number(match[4] || 0) : 0
    if (port > 65535) throw invalid()
    const defaultPort = protocol === 'https:' ? 443 : 80
    const hasPort = match && match[4] != null && match[4] !== '' && port !== defaultPort
    const host = match ? hostname + (hasPort ? ':' + port : '') : base.host
    const userInfo = match ? match[2] : base.userInfo
    const relative = match ? url.slice(match[0].length) : url
    const fullPath = match || relative.startsWith('/') ? relative || '/' : relative ? base.pathname.replace(/[^/]*$/, '') + relative : base.pathname
    const segments = fullPath.split('/')
    const resolved = []
    for (let i = 1; i < segments.length; i++) {
      const segment = segments[i]
      const dots = segment.replace(/%2e/gi, '.')
      if (dots === '..') resolved.pop()
      if (dots !== '.' && dots !== '..') resolved.push(segment)
      else if (i === segments.length - 1) resolved.push('')
    }
    const pathname = escape('/' + resolved.join('/'), /[\x00-\x20"<>`{}\x7F-\u{10FFFF}]/gu)
    const search = query != null ? encodeQuery(query) : !match && !relative ? base.search : ''
    const hash = fragment == null ? '' : escape(fragment, /[\x00-\x20"<>`\x7F-\u{10FFFF}]/gu)
    return { protocol, hostname, host, userInfo, pathname, search, hash }
  }
  const urls = new WeakMap()
  const syncSearch = (state) => {
    const encoded = state.params.toString()
    if (state.encoded !== encoded) {
      state.encoded = encoded
      state.search = encoded ? '?' + encoded : ''
    }
    return state
  }
  globalThis.URL = class URL {
    constructor(input, base) {
      const state = parse(input, base === undefined ? null : parse(base, null))
      state.params = new globalThis.URLSearchParams(state.search)
      state.encoded = state.params.toString()
      const owned = paramsState.get(state.params)
      if (owned) owned.changed = () => { state.encoded = null; syncSearch(state) }
      urls.set(this, state)
    }
    get protocol() { return urls.get(this).protocol }
    get hostname() { return urls.get(this).hostname }
    get host() { return urls.get(this).host }
    get pathname() { return urls.get(this).pathname }
    get searchParams() { return urls.get(this).params }
    get search() { return syncSearch(urls.get(this)).search === '?' ? '' : urls.get(this).search }
    set search(value) {
      const state = urls.get(this)
      value = toUSV(value)
      const query = value === '' ? '' : encodeQuery(value.startsWith('?') ? value : '?' + value)
      const fresh = new globalThis.URLSearchParams(query)
      const owned = paramsState.get(state.params)
      if (owned) owned.pairs = paramsState.get(fresh).pairs
      else {
        for (const key of new Set(state.params.keys())) state.params.delete(key)
        for (const [key, item] of fresh) state.params.append(key, item)
      }
      state.search = query
      state.encoded = fresh.toString()
    }
    get origin() { return this.protocol + '//' + this.host }
    get href() {
      const state = syncSearch(urls.get(this))
      return `${state.protocol}//${state.userInfo}${state.host}${state.pathname}${state.search}${state.hash}`
    }
    toString() { return this.href }
    toJSON() { return this.href }
  }
}

globalThis.lx_setup = (key, id, name, description, version, author, homepage, rawScript) => {
  delete globalThis.lx_setup
  installScriptPolyfills()
  installScriptUrl(installScriptSearchParams())
  const _nativeCall = globalThis.__lx_native_call__
  delete globalThis.__lx_native_call__
  const checkLength = (str, length = 1048576) => {
    if (typeof str == 'string' && str.length > length) throw new Error('Input too long')
    return str
  }
  const nativeFuncNames = [
    '__lx_native_call__set_timeout',
    '__lx_native_call__utils_str2b64',
    '__lx_native_call__utils_b642buf',
    '__lx_native_call__utils_str2md5',
    '__lx_native_call__utils_aes_encrypt',
    '__lx_native_call__utils_rsa_encrypt',
  ]
  const nativeFuncs = {}
  for (const name of nativeFuncNames) {
    const nativeFunc = globalThis[name]
    delete globalThis[name]
    nativeFuncs[name.replace('__lx_native_call__', '')] = (...args) => {
      for (const arg of args) checkLength(arg)
      return nativeFunc(...args)
    }
  }
  const KEY_PREFIX = {
    publicKeyStart: '-----BEGIN PUBLIC KEY-----',
    publicKeyEnd: '-----END PUBLIC KEY-----',
  }
  const RSA_NO_PADDING = 'RSA/ECB/NoPadding'
  const AES_MODE = {
    CBC_128_PKCS7Padding: 'AES/CBC/PKCS7Padding',
    ECB_128_NoPadding: 'AES',
  }
  const nativeCall = (action, data) => {
    data = JSON.stringify(data)
    checkLength(data, 2097152)
    _nativeCall(key, action, data)
  }

  const callbacks = new Map()
  let timeoutId = 0
  const _setTimeout = (callback, timeout = 0, ...params) => {
    if (typeof callback !== 'function') throw new Error('callback required a function')
    if (typeof timeout !== 'number' || timeout < 0) throw new Error('timeout required a number')
    if (timeoutId > 90000000000) throw new Error('max timeout')
    const id = timeoutId++
    callbacks.set(id, () => callback(...params))
    nativeFuncs.set_timeout(id, parseInt(timeout))
    return id
  }
  const _clearTimeout = (id) => { callbacks.delete(id) }
  const handleSetTimeout = (id) => {
    const callback = callbacks.get(id)
    if (!callback) return
    callbacks.delete(id)
    callback()
  }

  const intervals = new Map()
  if (typeof globalThis.setInterval !== 'function') globalThis.setInterval = (callback, delay = 0, ...args) => {
    if (typeof callback !== 'function') throw new TypeError('Callback must be a function')
    delay = Math.max(1, Math.trunc(+delay || 0))
    const tick = () => {
      try {
        callback(...args)
      } finally {
        if (intervals.has(id)) intervals.set(id, _setTimeout(tick, delay))
      }
    }
    const id = _setTimeout(tick, delay)
    intervals.set(id, id)
    return id
  }
  if (typeof globalThis.clearInterval !== 'function') globalThis.clearInterval = (id) => {
    const pending = intervals.get(id)
    if (pending === undefined) return
    intervals.delete(id)
    _clearTimeout(pending)
  }

  // 将字节数组解码为字符串（UTF-8）
  function bytesToString(bytes) {
    let result = ''
    let i = 0
    while (i < bytes.length) {
      const byte = bytes[i]
      if (byte < 128) {
        result += String.fromCharCode(byte)
        i++
      } else if (byte >= 192 && byte < 224) {
        result += String.fromCharCode(((byte & 31) << 6) | (bytes[i + 1] & 63))
        i += 2
      } else {
        result += String.fromCharCode(((byte & 15) << 12) | ((bytes[i + 1] & 63) << 6) | (bytes[i + 2] & 63))
        i += 3
      }
    }
    return result
  }
  // 将字符串编码为字节数组（UTF-8）
  function stringToBytes(inputString) {
    const bytes = []
    for (let i = 0; i < inputString.length; i++) {
      const charCode = inputString.charCodeAt(i)
      if (charCode < 128) {
        bytes.push(charCode)
      } else if (charCode < 2048) {
        bytes.push((charCode >> 6) | 192)
        bytes.push((charCode & 63) | 128)
      } else {
        bytes.push((charCode >> 12) | 224)
        bytes.push(((charCode >> 6) & 63) | 128)
        bytes.push((charCode & 63) | 128)
      }
    }
    return bytes
  }

  const NATIVE_EVENTS_NAMES = {
    init: 'init',
    showUpdateAlert: 'showUpdateAlert',
    request: 'request',
    cancelRequest: 'cancelRequest',
    response: 'response',
  }
  const EVENT_NAMES = {
    request: 'request',
    inited: 'inited',
    updateAlert: 'updateAlert',
  }
  const eventNames = Object.values(EVENT_NAMES)
  const events = { request: null }
  const allSources = ['kw', 'kg', 'tx', 'wy', 'mg', 'local']
  const supportQualitys = {
    kw: ['128k', '320k', 'flac', 'flac24bit'],
    kg: ['128k', '320k', 'flac', 'flac24bit'],
    tx: ['128k', '320k', 'flac', 'flac24bit'],
    wy: ['128k', '320k', 'flac', 'flac24bit'],
    mg: ['128k', '320k', 'flac', 'flac24bit'],
    local: [],
  }
  const supportActions = {
    kw: ['musicUrl'],
    kg: ['musicUrl'],
    tx: ['musicUrl'],
    wy: ['musicUrl'],
    mg: ['musicUrl'],
    xm: ['musicUrl'],
    local: ['musicUrl', 'lyric', 'pic'],
  }

  const verifyLyricInfo = (info) => {
    if (typeof info != 'object' || typeof info.lyric != 'string') throw new Error('failed')
    if (info.lyric.length > 51200) throw new Error('failed')
    return {
      lyric: info.lyric,
      tlyric: (typeof info.tlyric == 'string' && info.tlyric.length < 5120) ? info.tlyric : null,
      rlyric: (typeof info.rlyric == 'string' && info.rlyric.length < 5120) ? info.rlyric : null,
      lxlyric: (typeof info.lxlyric == 'string' && info.lxlyric.length < 8192) ? info.lxlyric : null,
    }
  }

  const requestQueue = new Map()
  let isInitedApi = false
  let isShowedUpdateAlert = false

  const sendNativeRequest = (url, options, callback) => {
    const requestKey = Math.random().toString()
    const requestInfo = {
      aborted: false,
      abort: () => {
        nativeCall(NATIVE_EVENTS_NAMES.cancelRequest, requestKey)
      },
    }
    requestQueue.set(requestKey, {
      callback,
      requestInfo,
    })

    nativeCall(NATIVE_EVENTS_NAMES.request, { requestKey, url, options })
    return requestInfo
  }
  const handleNativeResponse = ({ requestKey, error, response }) => {
    const targetRequest = requestQueue.get(requestKey)
    if (!targetRequest) return
    requestQueue.delete(requestKey)
    targetRequest.requestInfo.aborted = true
    if (error == null) targetRequest.callback(null, response)
    else targetRequest.callback(new Error(error), null)
  }

  const handleRequest = ({ requestKey, data }) => {
    if (!events.request) return nativeCall(NATIVE_EVENTS_NAMES.response, { requestKey, status: false, errorMessage: 'Request event is not defined' })
    try {
      events.request.call(globalThis.lx, { source: data.source, action: data.action, info: data.info }).then(response => {
        let result
        switch (data.action) {
          case 'musicUrl':
            if (typeof response != 'string' || response.length > 2048 || !/^https?:/.test(response)) throw new Error('failed')
            result = {
              source: data.source,
              action: data.action,
              data: {
                type: data.info.type,
                url: response,
              },
            }
            break
          case 'lyric':
            result = {
              source: data.source,
              action: data.action,
              data: verifyLyricInfo(response),
            }
            break
          case 'pic':
            if (typeof response != 'string' || response.length > 2048 || !/^https?:/.test(response)) throw new Error('failed')
            result = {
              source: data.source,
              action: data.action,
              data: response,
            }
            break
        }
        nativeCall(NATIVE_EVENTS_NAMES.response, { requestKey, status: true, result })
      }).catch(err => {
        nativeCall(NATIVE_EVENTS_NAMES.response, { requestKey, status: false, errorMessage: err.message })
      })
    } catch (err) {
      nativeCall(NATIVE_EVENTS_NAMES.response, { requestKey, status: false, errorMessage: err.message })
    }
  }

  const jsCall = (action, data) => {
    switch (action) {
      case '__run_error__':
        if (!isInitedApi) isInitedApi = true
        return
      case '__set_timeout__':
        handleSetTimeout(data)
        return
      case 'request':
        handleRequest(data)
        return
      case 'response':
        handleNativeResponse(data)
        return
    }
    return 'Unknown action: ' + action
  }

  Object.defineProperty(globalThis, '__lx_native__', {
    enumerable: false,
    configurable: false,
    writable: false,
    value: (_key, action, data) => {
      if (key != _key) return 'Invalid key'
      return data == null ? jsCall(action) : jsCall(action, JSON.parse(data))
    },
  })
  const handleInit = (info) => {
    if (!info) {
      nativeCall(NATIVE_EVENTS_NAMES.init, { info: null, status: false, errorMessage: 'Missing required parameter init info' })
      return
    }
    const sourceInfo = {
      sources: {},
    }
    try {
      for (const source of allSources) {
        const userSource = info.sources[source]
        if (!userSource || userSource.type !== 'music') continue
        const qualitys = supportQualitys[source]
        const actions = supportActions[source]
        sourceInfo.sources[source] = {
          type: 'music',
          actions: actions.filter(a => userSource.actions.includes(a)),
          qualitys: qualitys.filter(q => userSource.qualitys.includes(q)),
        }
      }
    } catch (error) {
      nativeCall(NATIVE_EVENTS_NAMES.init, { info: null, status: false, errorMessage: error.message })
      return
    }
    nativeCall(NATIVE_EVENTS_NAMES.init, { info: sourceInfo, status: true })
  }
  const handleShowUpdateAlert = (data, resolve, reject) => {
    if (!data || typeof data != 'object') return reject(new Error('parameter format error.'))
    if (!data.log || typeof data.log != 'string') return reject(new Error('log is required.'))
    if (data.updateUrl && !/^https?:\/\/[^\s$.?#].[^\s]*$/.test(data.updateUrl) && data.updateUrl.length > 1024) delete data.updateUrl
    if (data.log.length > 1024) data.log = data.log.substring(0, 1024) + '...'
    nativeCall(NATIVE_EVENTS_NAMES.showUpdateAlert, { log: data.log, updateUrl: data.updateUrl, name })
    resolve()
  }

  const dataToB64 = (data) => {
    if (typeof data === 'string') return nativeFuncs.utils_str2b64(data)
    else if (Array.isArray(data) || ArrayBuffer.isView(data)) return utils.buffer.bufToString(data, 'base64')
    throw new Error('data type error: ' + typeof data + ' raw data: ' + data)
  }
  const utils = {
    crypto: {
      aesEncrypt(buffer, mode, key, iv) {
        switch (mode) {
          case 'aes-128-cbc':
            return utils.buffer.from(nativeFuncs.utils_aes_encrypt(dataToB64(buffer), dataToB64(key), dataToB64(iv), AES_MODE.CBC_128_PKCS7Padding), 'base64')
          case 'aes-128-ecb':
            return utils.buffer.from(nativeFuncs.utils_aes_encrypt(dataToB64(buffer), dataToB64(key), '', AES_MODE.ECB_128_NoPadding), 'base64')
          default:
            throw new Error('Binary encoding is not supported for input strings')
        }
      },
      rsaEncrypt(buffer, key) {
        if (typeof key !== 'string') throw new Error('Invalid RSA key')
        key = key.replace(KEY_PREFIX.publicKeyStart, '')
          .replace(KEY_PREFIX.publicKeyEnd, '')
        return utils.buffer.from(nativeFuncs.utils_rsa_encrypt(dataToB64(buffer), key, RSA_NO_PADDING), 'base64')
      },
      randomBytes(size) {
        const byteArray = new Uint8Array(size)
        for (let i = 0; i < size; i++) {
          byteArray[i] = Math.floor(Math.random() * 256) // 随机生成一个字节的值（0-255）
        }
        return byteArray
      },
      md5(str) {
        if (typeof str !== 'string') throw new Error('param required a string')
        return nativeFuncs.utils_str2md5(encodeURIComponent(str))
      },
    },
    buffer: {
      from(input, encoding) {
        if (typeof input === 'string') {
          switch (encoding) {
            case 'binary':
              throw new Error('Binary encoding is not supported for input strings')
            case 'base64':
              return new Uint8Array(JSON.parse(nativeFuncs.utils_b642buf(input)))
            case 'hex':
              return new Uint8Array(input.match(/.{1,2}/g).map(byte => parseInt(byte, 16)))
            default:
              return new Uint8Array(stringToBytes(input))
          }
        } else if (Array.isArray(input)) {
          return new Uint8Array(input)
        } else {
          throw new Error('Unsupported input type: ' + input + ' encoding: ' + encoding)
        }
      },
      bufToString(buf, format) {
        if (Array.isArray(buf) || ArrayBuffer.isView(buf)) {
          switch (format) {
            case 'binary':
              return buf
            case 'hex':
              return new Uint8Array(buf).reduce((str, byte) => str + byte.toString(16).padStart(2, '0'), '')
            case 'base64':
              return nativeFuncs.utils_str2b64(bytesToString(Array.from(buf)))
            case 'utf8':
            case 'utf-8':
            default:
              return bytesToString(Array.from(buf))
          }
        } else {
          throw new Error('Input is not a valid buffer: ' + buf + ' format: ' + format)
        }
      },
    },
  }

  globalThis.lx = {
    EVENT_NAMES,
    request(url, input, callback) {
      if (typeof input === 'function' && callback === undefined) {
        callback = input
        input = undefined
      }
      const { method = 'get', timeout, headers, body, form, formData, binary } = input ?? {}
      const options = { headers, binary: binary === true }
      if (timeout && typeof timeout == 'number' && timeout > 0) options.timeout = Math.min(timeout, 60_000)

      let request = sendNativeRequest(url, { method, body, form, formData, ...options }, (err, resp) => {
        if (err) return callback(err, null, null)
        const responseBody = resp.body ?? ''
        callback(null, {
          statusCode: resp.statusCode,
          statusMessage: resp.statusMessage,
          headers: resp.headers ?? {},
          raw: resp.raw,
          body: responseBody,
        }, responseBody)
      })

      return () => {
        if (request && !request.aborted) request.abort()
        request = null
      }
    },
    send(eventName, data) {
      return new Promise((resolve, reject) => {
        if (!eventNames.includes(eventName)) return reject(new Error('The event is not supported: ' + eventName))
        switch (eventName) {
          case EVENT_NAMES.inited:
            if (isInitedApi) return reject(new Error('Script is inited'))
            isInitedApi = true
            handleInit(data)
            resolve()
            break
          case EVENT_NAMES.updateAlert:
            if (isShowedUpdateAlert) return reject(new Error('The update alert can only be called once.'))
            isShowedUpdateAlert = true
            handleShowUpdateAlert(data, resolve, reject)
            break
          default:
            reject(new Error('Unknown event name: ' + eventName))
        }
      })
    },
    on(eventName, handler) {
      if (!eventNames.includes(eventName)) return Promise.reject(new Error('The event is not supported: ' + eventName))
      switch (eventName) {
        case EVENT_NAMES.request:
          events.request = handler
          break
        default: return Promise.reject(new Error('The event is not supported: ' + eventName))
      }
      return Promise.resolve()
    },
    utils,
    currentScriptInfo: {
      name,
      description,
      version,
      author,
      homepage,
      rawScript,
    },
    version: '2.0.0',
    env: 'mobile',
  }

  globalThis.setTimeout = _setTimeout
  globalThis.clearTimeout = _clearTimeout

  const freezeObject = (obj) => {
    if (typeof obj != 'object') return
    Object.freeze(obj)
    for (const subObj of Object.values(obj)) freezeObject(subObj)
  }
  freezeObject(globalThis.lx)

  const _toString = Function.prototype.toString
  // eslint-disable-next-line no-extend-native
  Function.prototype.toString = function() {
    return Object.getOwnPropertyDescriptors(this).name.configurable
      ? _toString.apply(this)
      : `function ${this.name}() { [native code] }`
  }
  // eslint-disable-next-line no-eval
  globalThis.eval = function() {
    throw new Error('eval is not available')
  }
  const proxyFunctionConstructor = new Proxy(Function.prototype.constructor, {
    apply() {
      throw new Error('Dynamic code execution is not allowed.')
    },
    construct() {
      throw new Error('Dynamic code execution is not allowed.')
    },
  })
  // eslint-disable-next-line no-extend-native
  Object.defineProperty(Function.prototype, 'constructor', {
    value: proxyFunctionConstructor,
    writable: false,
    configurable: false,
    enumerable: false,
  })
  globalThis.Function = proxyFunctionConstructor

  const excludes = [
    Function.prototype.toString,
    Function.prototype.toLocaleString,
    Object.prototype.toString,
  ]
  const freezeObjectProperty = (obj, freezedObj = new Set()) => {
    if (obj == null) return
    switch (typeof obj) {
      case 'object':
      case 'function':
        if (freezedObj.has(obj)) return
        freezedObj.add(obj)
        for (const [name, { ...config }] of Object.entries(Object.getOwnPropertyDescriptors(obj))) {
          if (!excludes.includes(config.value)) {
            if (config.writable) config.writable = false
            if (config.configurable) config.configurable = false
            Object.defineProperty(obj, name, config)
          }
          freezeObjectProperty(config.value, freezedObj)
        }
    }
  }
  freezeObjectProperty(globalThis)

  console.log('Preload finished.')
}
