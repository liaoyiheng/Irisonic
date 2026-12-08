(function () {
  'use strict';

  var STORAGE_ACCESS = 'irisonic_admin_access';
  var STORAGE_REFRESH = 'irisonic_admin_refresh';
  var STORAGE_USER = 'irisonic_admin_user';
  var STORAGE_DEVICE = 'irisonic_admin_device_id';
  var API_BASE = '/api/v1';

  var refreshPromise = null;
  var authExpiredHandler = null;

  function getDeviceId() {
    var id = localStorage.getItem(STORAGE_DEVICE);
    if (!id) {
      var rand = Array.from(crypto.getRandomValues(new Uint8Array(8)))
        .map(function (b) { return b.toString(16).padStart(2, '0'); })
        .join('');
      id = 'web-admin-' + rand;
      localStorage.setItem(STORAGE_DEVICE, id);
    }
    return id;
  }

  function getDeviceName() {
    var ua = navigator.userAgent || '';
    var browser = 'Web Browser';
    if (ua.indexOf('Edg/') !== -1) browser = 'Edge';
    else if (ua.indexOf('Chrome/') !== -1) browser = 'Chrome';
    else if (ua.indexOf('Firefox/') !== -1) browser = 'Firefox';
    else if (ua.indexOf('Safari/') !== -1) browser = 'Safari';
    var os = 'Desktop';
    if (/Windows/i.test(ua)) os = 'Windows';
    else if (/Mac OS X|Macintosh/i.test(ua)) os = 'macOS';
    else if (/Android/i.test(ua)) os = 'Android';
    else if (/iPhone|iPad/i.test(ua)) os = 'iOS';
    else if (/Linux/i.test(ua)) os = 'Linux';
    return 'Admin Console (' + browser + ' / ' + os + ')';
  }

  function getAccessToken() {
    return localStorage.getItem(STORAGE_ACCESS) || '';
  }

  function getRefreshToken() {
    return localStorage.getItem(STORAGE_REFRESH) || '';
  }

  function getUser() {
    try {
      var raw = localStorage.getItem(STORAGE_USER);
      return raw ? JSON.parse(raw) : null;
    } catch (_) {
      return null;
    }
  }

  function saveAuth(data) {
    if (data.access_token) localStorage.setItem(STORAGE_ACCESS, data.access_token);
    if (data.refresh_token) localStorage.setItem(STORAGE_REFRESH, data.refresh_token);
    if (data.user) localStorage.setItem(STORAGE_USER, JSON.stringify(data.user));
  }

  function clearAuth() {
    localStorage.removeItem(STORAGE_ACCESS);
    localStorage.removeItem(STORAGE_REFRESH);
    localStorage.removeItem(STORAGE_USER);
  }

  async function extractError(res) {
    var fallback = '请求失败 (' + res.status + ')';
    try {
      var ct = res.headers.get('content-type') || '';
      if (ct.indexOf('application/json') !== -1) {
        var json = await res.json();
        return json.error || json.message || json.detail || fallback;
      }
      var text = (await res.text()).trim();
      return text || fallback;
    } catch (_) {
      return fallback;
    }
  }

  async function refreshTokens() {
    if (refreshPromise) return refreshPromise;
    var rt = getRefreshToken();
    if (!rt) throw new Error('登录状态已过期');

    refreshPromise = (async function () {
      var res = await fetch(API_BASE + '/auth/refresh', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ refresh_token: rt })
      });
      if (!res.ok) {
        clearAuth();
        throw new Error(await extractError(res));
      }
      var data = await res.json();
      if (!data.user || data.user.role !== 'admin') {
        clearAuth();
        throw new Error('该账号不是管理员，请在客户端使用');
      }
      saveAuth(data);
      return data;
    })();

    try {
      return await refreshPromise;
    } finally {
      refreshPromise = null;
    }
  }

  async function request(path, options, allowRetry) {
    if (allowRetry === undefined) allowRetry = true;
    var opts = Object.assign({ method: 'GET' }, options || {});
    var headers = Object.assign({}, opts.headers || {});
    var token = getAccessToken();
    if (token) headers.Authorization = 'Bearer ' + token;
    if (opts.body !== undefined && typeof opts.body !== 'string') {
      headers['Content-Type'] = 'application/json';
      opts.body = JSON.stringify(opts.body);
    }
    opts.headers = headers;

    var res = await fetch(API_BASE + path, opts);
    if (res.status === 401 && allowRetry && getRefreshToken()) {
      try {
        await refreshTokens();
        return await request(path, options, false);
      } catch (err) {
        clearAuth();
        if (typeof authExpiredHandler === 'function') authExpiredHandler(err);
        throw err;
      }
    }
    if (!res.ok) {
      if (res.status === 401) {
        clearAuth();
        if (typeof authExpiredHandler === 'function') authExpiredHandler(new Error('登录已失效，请重新登录'));
      }
      throw new Error(await extractError(res));
    }
    if (res.status === 204) return null;
    var ct = res.headers.get('content-type') || '';
    if (ct.indexOf('application/json') !== -1) return await res.json();
    return await res.text();
  }

  async function login(username, password) {
    var res = await fetch(API_BASE + '/auth/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        username: username,
        password: password,
        device_id: getDeviceId(),
        device_name: getDeviceName(),
        platform: 'web'
      })
    });
    if (!res.ok) throw new Error(await extractError(res));
    var data = await res.json();
    if (!data.user || data.user.role !== 'admin') {
      if (data.access_token) {
        fetch(API_BASE + '/auth/logout', {
          method: 'POST',
          headers: { Authorization: 'Bearer ' + data.access_token }
        }).catch(function () {});
      }
      throw new Error('该账号不是管理员，请在客户端使用');
    }
    saveAuth(data);
    return data;
  }

  async function logout() {
    var token = getAccessToken();
    clearAuth();
    if (token) {
      try {
        await fetch(API_BASE + '/auth/logout', {
          method: 'POST',
          headers: { Authorization: 'Bearer ' + token }
        });
      } catch (_) {}
    }
  }

  async function downloadBackup() {
    async function fetchBinary(retry) {
      var res = await fetch(API_BASE + '/admin/backup', {
        method: 'GET',
        headers: { Authorization: 'Bearer ' + getAccessToken() }
      });
      if (res.status === 401 && retry && getRefreshToken()) {
        await refreshTokens();
        return fetchBinary(false);
      }
      if (!res.ok) throw new Error(await extractError(res));
      return await res.blob();
    }
    var blob = await fetchBinary(true);
    var url = URL.createObjectURL(blob);
    var a = document.createElement('a');
    a.href = url;
    a.download = 'irisonic-backup.db';
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(function () { URL.revokeObjectURL(url); }, 1500);
  }

  function updatesPath(platform) {
    return '/admin/updates/' + encodeURIComponent(platform);
  }

  async function recoverUploadAuth(token) {
    try {
      if (getAccessToken() === token) await refreshTokens();
      if (!getAccessToken()) throw new Error('登录状态已过期');
    } catch (err) {
      if (getAccessToken() === token || !getAccessToken()) {
        clearAuth();
        if (typeof authExpiredHandler === 'function') authExpiredHandler(err);
      }
      throw new Error('登录已失效，请重新登录后手动发起上传。');
    }
    throw new Error('登录状态已刷新，请手动重新发起上传。文件未自动重传。');
  }

  function uploadUpdatePackage(platform, arch, file, onProgress) {
    var xhr = new XMLHttpRequest();
    var token = getAccessToken();
    var done = new Promise(function (resolve, reject) {
      xhr.open('POST', API_BASE + updatesPath(platform) + '/packages?arch=' + encodeURIComponent(arch));
      xhr.setRequestHeader('Authorization', 'Bearer ' + token);
      xhr.setRequestHeader('Content-Type', 'application/octet-stream');
      xhr.responseType = 'json';
      xhr.timeout = 31 * 60 * 1000;
      xhr.upload.onprogress = function (event) { onProgress(event.loaded, false); };
      xhr.upload.onload = function () { onProgress(file.size, true); };
      xhr.onabort = function () { reject(new DOMException('已取消传输', 'AbortError')); };
      xhr.onerror = function () { reject(new Error('上传连接中断，请刷新草稿列表确认结果。')); };
      xhr.ontimeout = function () { reject(new Error('上传等待超时，请刷新草稿列表确认结果。')); };
      xhr.onload = function () {
        if (xhr.status === 201 && xhr.response) return resolve(xhr.response);
        if (xhr.status === 401) return recoverUploadAuth(token).catch(reject);
        var body = xhr.response || {};
        var messages = {
          400: '安装包或所选架构无效。', 403: '当前账号没有上传权限。',
          409: '草稿容量或状态冲突，请刷新草稿列表。', 413: '文件超过服务端允许的上传大小。'
        };
        reject(new Error(body.error || body.message || body.detail || messages[xhr.status] ||
          '上传失败 (' + xhr.status + ')，请刷新草稿列表确认结果。'));
      };
      xhr.send(file);
    });
    return { done: done, cancel: function () { xhr.abort(); } };
  }

  window.IrisonicAPI = {
    setAuthExpiredHandler: function (fn) { authExpiredHandler = fn; },
    getDeviceId: getDeviceId,
    getUser: getUser,
    isAuthenticated: function () { return !!(getAccessToken() && getUser()); },
    clearAuth: clearAuth,
    login: login,
    logout: logout,
    getOverview: function () { return request('/admin/overview'); },
    listUsers: function () { return request('/admin/users'); },
    createUser: function (payload) { return request('/admin/users', { method: 'POST', body: payload }); },
    updateUser: function (id, payload) { return request('/admin/users/' + encodeURIComponent(id), { method: 'PATCH', body: payload }); },
    resetPassword: function (id, newPassword) {
      return request('/admin/users/' + encodeURIComponent(id) + '/reset-password', { method: 'POST', body: { new_password: newPassword } });
    },
    deleteUser: function (id) { return request('/admin/users/' + encodeURIComponent(id), { method: 'DELETE' }); },
    listGroups: function () { return request('/admin/groups'); },
    createGroup: function (payload) { return request('/admin/groups', { method: 'POST', body: payload }); },
    updateGroup: function (id, payload) { return request('/admin/groups/' + encodeURIComponent(id), { method: 'PATCH', body: payload }); },
    deleteGroup: function (id) { return request('/admin/groups/' + encodeURIComponent(id), { method: 'DELETE' }); },
    listSources: function () { return request('/admin/sources'); },
    createSource: function (payload) { return request('/admin/sources', { method: 'POST', body: payload }); },
    updateSource: function (id, payload) { return request('/admin/sources/' + encodeURIComponent(id), { method: 'PATCH', body: payload }); },
    refreshSource: function (id) { return request('/admin/sources/' + encodeURIComponent(id) + '/refresh', { method: 'POST' }); },
    deleteSource: function (id) { return request('/admin/sources/' + encodeURIComponent(id), { method: 'DELETE' }); },
    listSessions: function () { return request('/admin/sessions'); },
    deleteSession: function (id) { return request('/admin/sessions/' + encodeURIComponent(id), { method: 'DELETE' }); },
    getUpdates: function (platform) { return request(updatesPath(platform), { cache: 'no-store' }); },
    listUpdatePackages: function (platform) { return request(updatesPath(platform) + '/packages', { cache: 'no-store' }); },
    deleteUpdatePackage: function (platform, filename) {
      return request(updatesPath(platform) + '/packages/' + encodeURIComponent(filename), { method: 'DELETE' });
    },
    uploadUpdatePackage: uploadUpdatePackage,
    publishUpdate: function (platform, manifest, expectedActive) {
      return request(updatesPath(platform) + '/publish', { method: 'POST', body: { manifest: manifest, expected_active: expectedActive } });
    },
    rollbackUpdate: function (platform, version, expectedActive) {
      return request(updatesPath(platform) + '/rollback', { method: 'POST', body: { version: version, expected_active: expectedActive, confirm: true } });
    },
    downloadBackup: downloadBackup
  };
})();
