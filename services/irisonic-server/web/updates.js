(function () {
  'use strict';

  var API = window.IrisonicAPI;
  var esc = window.IrisonicViews.esc;
  var PLATFORMS = { android: 'Android', windows: 'Windows' };
  var ARCHITECTURES = { android: ['arm64-v8a', 'armeabi-v7a', 'x86', 'x86_64', 'universal'], windows: ['x86_64'] };
  var EXTENSIONS = { android: '.apk', windows: '.exe' };
  var MAX_MANIFEST_BYTES = 1024 * 1024;
  var MAX_PACKAGE_BYTES = 1024 * 1024 * 1024;
  var SEMVER = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([\da-z-]+(?:\.[\da-z-]+)*))?(?:\+[\da-z-]+(?:\.[\da-z-]+)*)?$/i;

  function parseManifest(text) {
    var manifest;
    try { manifest = JSON.parse(text); }
    catch (_) { throw new Error('无法解析 manifest：文件必须是有效的 JSON。'); }
    if (!manifest || typeof manifest.version !== 'string' || !manifest.version.trim() ||
        !Number.isSafeInteger(manifest.version_code) || manifest.version_code <= 0 ||
        typeof manifest.notes !== 'string' || !Array.isArray(manifest.packages) || !manifest.packages.length) {
      throw new Error('请检查 manifest 的版本、版本码、说明和安装包字段。');
    }
    if (manifest.packages.some(function (pkg) {
      return !pkg || typeof pkg.arch !== 'string' || !pkg.arch.trim() ||
        typeof pkg.filename !== 'string' || !pkg.filename.trim() ||
        !Number.isSafeInteger(pkg.size) || pkg.size <= 0 ||
        typeof pkg.sha256 !== 'string' || !/^[a-f0-9]{64}$/i.test(pkg.sha256);
    })) throw new Error('安装包须包含架构、文件名、正整数字节数和 64 位十六进制 SHA-256。');
    return manifest;
  }

  function formatDate(value) {
    if (value == null || value === '') return '—';
    var date = new Date(value);
    return isNaN(date.getTime()) ? String(value) : date.toLocaleString();
  }

  function packageTitle(pkg) { return '<strong>' + esc(pkg.arch) + ' · ' + esc(pkg.filename) + '</strong>'; }

  function packageList(items, draftHead) {
    return '<ul class="updates-packages" aria-label="' + (draftHead ? '已上传草稿' : '安装包') + '">' +
      items.map(function (pkg, index) {
        return '<li>' + (draftHead ? draftHead(pkg, index) : packageTitle(pkg)) + '<span>' + esc(pkg.size) +
          ' B</span><code>SHA-256: ' + esc(pkg.sha256) + '</code></li>';
      }).join('') + '</ul>';
  }

  function manifestDetails(manifest) {
    return '<p class="updates-meta">版本码：' + esc(manifest.version_code) + '</p>' +
      '<p class="updates-notes">' + esc(manifest.notes || '暂无版本说明') + '</p>' + packageList(manifest.packages);
  }

  function section(title, body) {
    return '<section class="glass-card section-card"><h3 class="section-title">' + title + '</h3>' + body + '</section>';
  }

  function renderReleases(data) {
    var current = data.releases.find(function (entry) { return entry.manifest.version === data.active; });
    var active = data.active === null ? '<p class="updates-meta">尚未发布版本</p>' :
      '<p><strong>' + esc(data.active) + '</strong> <span class="badge badge-success">生效中</span></p>' +
      (current ? manifestDetails(current.manifest) : '');
    var history = data.releases.map(function (entry, index) {
      var version = entry.manifest.version;
      var action = version === data.active ? '<span class="badge badge-success">生效中</span>' :
        '<button type="button" class="btn btn-danger btn-sm" data-rollback="' + index + '">回滚到此版本</button>';
      return '<li class="updates-release"><div class="updates-release-head"><div><strong>' + esc(version) +
        '</strong><p class="updates-meta">' + (entry.published_at == null ? '发布时间未知' : '发布于 ' + esc(formatDate(entry.published_at))) + ' · ' +
        esc(entry.published_by || '—') + '</p></div>' + action + '</div>' +
        '<details><summary>版本说明与安装包</summary>' + manifestDetails(entry.manifest) + '</details></li>';
    }).reverse().join('');
    return section('当前版本', active) + section('历史版本', history ? '<ul class="updates-list">' + history + '</ul>' :
      '<p class="updates-meta">暂无历史版本</p>');
  }

  function renderAudit(audit) {
    var rows = audit.map(function (entry) {
      var action = entry.action === 'publish' ? '发布' : entry.action === 'rollback' ? '回滚' : entry.action;
      return '<tr><td>' + esc(action) + '</td><td>' + esc(entry.version) + '</td><td>' +
        esc(formatDate(entry.at)) + '</td><td>' + esc(entry.actor || '—') + '</td></tr>';
    }).reverse().join('');
    return section('发布记录', rows ? '<div class="table-wrap" tabindex="0" aria-label="发布记录"><table class="data-table">' +
      '<thead><tr><th scope="col">操作</th><th scope="col">版本</th><th scope="col">时间</th><th scope="col">管理员</th></tr></thead>' +
      '<tbody>' + rows + '</tbody></table></div>' : '<p class="updates-meta">暂无发布记录</p>');
  }

  function packagePanel() {
    return section('上传安装包草稿',
      '<p class="updates-meta">上传只保存私有草稿，不会发布。文件格式检查不能证明签名、包身份或架构；请选择已签名的正式包，并核对架构。</p>' +
      '<div class="updates-fields"><div class="field"><label for="updates-arch">安装包架构</label>' +
      '<select id="updates-arch"></select></div><div class="field"><label for="updates-package">本地安装包（最大 1 GiB）</label>' +
      '<input id="updates-package" type="file"></div></div>' +
      '<div class="quick-actions"><button type="button" class="btn btn-soft" data-upload>上传草稿…</button>' +
      '<button type="button" class="btn" data-cancel-upload hidden>取消上传</button>' +
      '<button type="button" class="btn" data-reload-packages>刷新草稿列表</button></div>' +
      '<div class="updates-transfer" data-transfer hidden><progress max="100" aria-label="安装包传输进度"></progress>' +
      '<span data-transfer-value aria-hidden="true"></span></div><p class="updates-meta" role="status" data-upload-status hidden></p>' +
      '<p class="updates-meta" role="status" data-package-status hidden></p><div data-package-list></div>') +
      section('用草稿准备新版本',
        '<p class="updates-meta">从上方草稿中选择要发布的安装包，每个架构最多选一个。刷新页面后可重新选择草稿。</p>' +
        '<div class="updates-fields"><div class="field"><label for="updates-version">版本（SemVer）</label>' +
        '<input type="text" id="updates-version" placeholder="例如 1.2.3" maxlength="128"></div>' +
        '<div class="field"><label for="updates-version-code">版本码（正整数）</label>' +
        '<input type="text" inputmode="numeric" id="updates-version-code" maxlength="16"></div></div>' +
        '<div class="field"><label for="updates-release-notes">版本说明</label>' +
        '<textarea id="updates-release-notes" maxlength="65536"></textarea></div>' +
        '<button type="button" class="btn btn-soft" data-build-preview>预览版本</button>' +
        '<p class="updates-meta" role="status" data-compose-status hidden></p><div class="updates-preview" data-compose-preview hidden></div>' +
        '<button type="button" class="btn btn-accent" data-publish-composed hidden>确认发布…</button>');
  }

  function createPanel(container) {
    var root = document.createElement('div');
    root.className = 'updates-page';
    root.innerHTML = '<div class="segmented" role="group" aria-label="更新平台">' +
      '<button type="button" data-platform="android">Android</button><button type="button" data-platform="windows">Windows</button></div>' +
      '<p class="updates-status" role="status" hidden></p><div class="updates-sections" data-update-data></div>' +
      packagePanel() + '<section class="glass-card section-card" data-import-card hidden><h3 class="section-title">导入版本清单</h3>' +
      '<p class="updates-meta">只导入 manifest JSON，不上传安装包。请先上传草稿，或按原有方式暂存安装包。</p>' +
      '<div class="field"><label for="updates-file">选择 manifest JSON</label>' +
      '<input type="file" id="updates-file" accept=".json,application/json"></div>' +
      '<p class="updates-meta" role="status" data-import-status></p><div data-preview></div>' +
      '<div class="quick-actions" data-draft-actions hidden><button type="button" class="btn btn-accent" data-publish>确认发布…</button>' +
      '<button type="button" class="btn" data-discard>清除暂存</button></div></section>' +
      '<p class="updates-status" role="status" data-release-result hidden></p><div data-audit></div>' +
      '<dialog class="updates-dialog modal-dialog" aria-labelledby="updates-confirm-title" aria-describedby="updates-confirm-text">' +
      '<div class="modal-head"><h3 class="modal-title" id="updates-confirm-title"></h3></div>' +
      '<p class="modal-body" id="updates-confirm-text"></p><form method="dialog" class="modal-foot">' +
      '<button type="submit" class="btn" autofocus>取消</button><button type="button" class="btn" data-confirm></button></form></dialog>';
    container.replaceChildren(root);
    return root;
  }

  function bindDraft(root, getPlatform, toast) {
    var file = root.querySelector('#updates-file');
    var draftStatus = root.querySelector('[data-import-status]');
    var preview = root.querySelector('[data-preview]');
    var actions = root.querySelector('[data-draft-actions]');
    var drafts = { android: null, windows: null };
    var importId = 0;

    function getDraft() { return drafts[getPlatform()]; }

    function renderDraft() {
      var draft = getDraft();
      preview.innerHTML = draft ? '<p><strong>' + esc(draft.manifest.version) + '</strong></p>' +
        manifestDetails(draft.manifest) : '';
      draftStatus.textContent = draft ? '已暂存：' + draft.name : '';
      actions.hidden = !draft;
    }

    function clearDraft() {
      ++importId;
      drafts[getPlatform()] = null;
      renderDraft();
    }

    file.addEventListener('change', async function () {
      var selected = file.files[0];
      if (!selected) return;
      file.value = '';
      clearDraft();
      var id = importId;
      try {
        if (selected.size > MAX_MANIFEST_BYTES) throw new Error('manifest JSON 文件不能超过 1 MiB。');
        var manifest = parseManifest(await selected.text());
        if (id !== importId) return;
        drafts[getPlatform()] = { name: selected.name, manifest: manifest };
        renderDraft();
      } catch (err) {
        if (id !== importId) return;
        draftStatus.textContent = err.message || '导入 manifest 失败';
        toast(err.message || '导入 manifest 失败', 'error');
      }
    });
    return {
      get: getDraft, clear: clearDraft,
      switchPlatform: function () { ++importId; renderDraft(); },
      destroy: function () { ++importId; }
    };
  }

  function bindPackageDrafts(root, getPlatform) {
    var arch = root.querySelector('#updates-arch');
    var file = root.querySelector('#updates-package');
    var version = root.querySelector('#updates-version');
    var versionCode = root.querySelector('#updates-version-code');
    var notes = root.querySelector('#updates-release-notes');
    var list = root.querySelector('[data-package-list]');
    var status = root.querySelector('[data-compose-status]');
    var preview = root.querySelector('[data-compose-preview]');
    var publish = root.querySelector('[data-publish-composed]');
    var drafts = { android: {}, windows: {} };
    var packages = [], selected = new Map(), composed = null;

    function invalidate() {
      composed = null;
      preview.hidden = publish.hidden = status.hidden = true;
    }

    function renderPackages(items) {
      packages = items;
      selected.forEach(function (filename, abi) {
        if (!items.some(function (pkg) { return pkg.arch === abi && pkg.filename === filename; })) selected.delete(abi);
      });
      if (composed && composed.packages.some(function (pkg) {
        return !items.some(function (item) {
          return item.filename === pkg.filename && item.arch === pkg.arch &&
            item.size === pkg.size && item.sha256 === pkg.sha256;
        });
      })) invalidate();
      list.innerHTML = items.length ? packageList(items, function (pkg, index) {
        return '<div class="updates-package-head"><label><input type="checkbox" data-select-package="' + index + '"' +
          (selected.get(pkg.arch) === pkg.filename ? ' checked' : '') + '> ' + packageTitle(pkg) +
          '</label><button type="button" class="btn btn-danger btn-sm" data-delete-package="' + index + '">删除草稿…</button></div>';
      }) : '<p class="updates-meta">当前平台还没有上传草稿。</p>';
    }

    list.addEventListener('change', function (event) {
      var checkbox = event.target;
      var pkg = packages[checkbox.dataset.selectPackage];
      if (!pkg) return;
      if (checkbox.checked) selected.set(pkg.arch, pkg.filename);
      else selected.delete(pkg.arch);
      list.querySelectorAll('[data-select-package]').forEach(function (control, index) {
        var item = packages[index];
        control.checked = selected.get(item.arch) === item.filename;
      });
      invalidate();
    });
    [version, versionCode, notes].forEach(function (field) { field.addEventListener('input', invalidate); });

    function buildPreview(active) {
      var value = version.value.trim();
      var code = Number(versionCode.value);
      var parts = SEMVER.exec(value);
      var chosen = packages.filter(function (pkg) { return selected.get(pkg.arch) === pkg.filename; });
      var error = '';
      if (!parts || (parts[4] && parts[4].split('.').some(function (id) { return /^0\d+$/.test(id); }))) {
        error = '请输入有效的 SemVer 版本（例如 1.2.3）。';
      } else if (!/^[1-9]\d*$/.test(versionCode.value) || !Number.isSafeInteger(code)) {
        error = '版本码须为不超过 9007199254740991 的正整数，且应高于已发布版本。';
      } else if (new TextEncoder().encode(notes.value).length > 64 * 1024) {
        error = '版本说明不能超过 64 KiB（按 UTF-8 计）。';
      } else if (!chosen.length) {
        error = '请至少选择一个本平台的草稿安装包。';
      }
      invalidate();
      if (error) {
        status.textContent = error;
        status.hidden = false;
        return;
      }
      composed = { version: value, version_code: code, notes: notes.value, packages: chosen };
      preview.innerHTML = '<p><strong>' + esc(PLATFORMS[getPlatform()]) + ' · ' + esc(value) + '</strong></p>' +
        '<p class="updates-meta">当前生效：' + esc(active === null ? '无' : active) + '</p>' + manifestDetails(composed);
      preview.hidden = publish.hidden = false;
    }

    function switchPlatform(previous) {
      if (previous) drafts[previous] = { version: version.value, code: versionCode.value, notes: notes.value, selected: selected };
      var platform = getPlatform();
      var state = drafts[platform];
      selected = state.selected || new Map();
      version.value = state.version || '';
      versionCode.value = state.code || '';
      notes.value = state.notes || '';
      arch.replaceChildren(...ARCHITECTURES[platform].map(function (abi) { return new Option(abi, abi); }));
      file.value = '';
      file.accept = EXTENSIONS[platform];
      packages = [];
      list.replaceChildren();
      invalidate();
    }

    return {
      switchPlatform: switchPlatform, render: renderPackages, buildPreview: buildPreview, invalidate: invalidate,
      manifest: function () { return composed; },
      packageAt: function (index) { return packages[index]; },
      file: file, arch: arch
    };
  }

  function bindConfirmation(root, submit) {
    var dialog = root.querySelector('dialog');
    var confirmButton = dialog.querySelector('[data-confirm]');
    var confirmation;
    function close() {
      if (dialog.open) dialog.close();
    }
    confirmButton.addEventListener('click', function () {
      if (!dialog.open) return;
      close();
      submit(confirmation);
    });
    function open(action, verb, detail) {
      confirmation = action;
      dialog.querySelector('h3').textContent = '确认' + verb;
      dialog.querySelector('.modal-body').textContent = detail;
      confirmButton.textContent = '确认' + verb;
      confirmButton.className = 'btn ' + (action.kind === 'rollback' || action.kind === 'delete' ? 'btn-danger-solid' : 'btn-accent');
      dialog.showModal();
    }
    function openRelease(kind, manifest, platform, expected) {
      var rollback = kind === 'rollback';
      var verb = rollback ? '回滚' : '发布';
      open({ kind: kind, manifest: manifest, platform: platform, expected: expected }, verb,
        PLATFORMS[platform] + ' 当前版本：' + (expected === null ? '无' : expected) + '。' +
        verb + '后，生效版本将切换为「' + manifest.version + '」。' + (rollback ? '已升级客户端不会自动降级。' :
          '\n本次安装包：\n' + manifest.packages.map(function (pkg) { return pkg.arch + ' · ' + pkg.filename; }).join('\n')));
    }
    return { open: open, openRelease: openRelease, close: close };
  }

  function bindTransfer(root, draft) {
    var row = root.querySelector('[data-transfer]');
    var progress = row.querySelector('progress');
    var value = row.querySelector('[data-transfer-value]');
    var status = root.querySelector('[data-upload-status]');
    var cancelButton = root.querySelector('[data-cancel-upload]');
    var transfer = null;

    function message(text) {
      status.hidden = !text;
      status.textContent = text;
    }
    function cancel() {
      if (!transfer) return;
      cancelButton.disabled = true;
      transfer.cancel();
    }
    cancelButton.addEventListener('click', cancel);

    async function upload(action) {
      row.hidden = cancelButton.hidden = cancelButton.disabled = false;
      progress.value = 0;
      value.textContent = '0%';
      message('正在传输「' + action.file.name + '」…');
      try {
        transfer = API.uploadUpdatePackage(action.platform, action.arch, action.file, function (bytes, sent) {
          var percent = Math.min(100, Math.floor(bytes / action.file.size * 100));
          progress.value = percent;
          value.textContent = percent + '%';
          if (sent) message('文件已传输，等待服务端保存草稿…');
        });
        var pkg = await transfer.done;
        draft.file.value = '';
        message('草稿已保存，未发布：' + pkg.arch + ' · ' + pkg.filename);
      } catch (err) {
        if (err.name !== 'AbortError') throw err;
        message('已取消传输，没有自动重传。若服务端已保存，可在草稿列表中查看。');
      } finally {
        transfer = null;
        cancelButton.hidden = row.hidden = true;
      }
    }
    return { upload: upload, cancel: cancel, message: message };
  }

  function bindPackageActions(packages, transfer, confirmation) {
    return function (button, platform) {
      var pkg = packages.packageAt(button.dataset.deletePackage);
      if (pkg) return confirmation.open({ kind: 'delete', platform: platform, filename: pkg.filename }, '删除草稿',
        PLATFORMS[platform] + ' · ' + pkg.arch + '\n删除「' + pkg.filename + '」后无法恢复。');
      if (!button.hasAttribute('data-upload')) return;
      var file = packages.file.files[0];
      if (!file) return transfer.message('请先选择本地安装包。');
      if (!file.name.toLowerCase().endsWith(EXTENSIONS[platform])) return transfer.message('请选择 ' + EXTENSIONS[platform] + ' 文件。');
      if (!file.size || file.size > MAX_PACKAGE_BYTES) return transfer.message('文件必须非空且不能超过 1 GiB。');
      var arch = packages.arch.value;
      confirmation.open({ kind: 'upload', platform: platform, arch: arch, file: file }, '上传草稿',
        PLATFORMS[platform] + ' · ' + arch + '\n' + file.name + '（' + file.size + ' B）\n仅保存草稿，不发布。');
    };
  }

  function bindReleaseData(root, getPlatform, isBusy, toast) {
    var status = root.querySelector('.updates-status');
    var data = null, loadId = 0;
    function render() {
      root.querySelector('[data-update-data]').innerHTML = data ? renderReleases(data) : '';
      root.querySelector('[data-audit]').innerHTML = data ? renderAudit(data.audit) : '';
      root.querySelector('[data-import-card]').hidden = !data;
      root.querySelector('[data-build-preview]').disabled = isBusy() || !data;
      root.querySelectorAll('[data-rollback]').forEach(function (button) { button.disabled = isBusy(); });
    }
    async function refresh() {
      var id = ++loadId;
      data = null;
      render();
      message('正在加载 ' + PLATFORMS[getPlatform()] + ' 版本数据…');
      try {
        var result = await API.getUpdates(getPlatform());
        if (id !== loadId) return;
        data = result;
        render();
        status.hidden = true;
      } catch (err) {
        if (id !== loadId) return;
        message('加载版本数据失败。请使用顶部刷新按钮重试。');
        toast(err.message || '加载版本数据失败', 'error');
      }
    }
    function message(text) { status.hidden = false; status.textContent = text; }
    render();
    return { refresh: refresh, message: message, get: function () { return data; }, invalidate: function () { ++loadId; } };
  }

  function mount(container, toast) {
    var root = createPanel(container);
    var platform = 'android', disposed = false, busy = false, packageLoadId = 0;
    function getPlatform() { return platform; }
    var releases = bindReleaseData(root, getPlatform, function () { return busy; }, toast);
    var draft = bindDraft(root, getPlatform, toast);
    var packages = bindPackageDrafts(root, getPlatform);
    var transfer = bindTransfer(root, packages);
    var confirmation = bindConfirmation(root, submitUpdate);
    var packageAction = bindPackageActions(packages, transfer, confirmation);
    var reload = root.querySelector('[data-reload-packages]');
    var packageStatus = root.querySelector('[data-package-status]');
    var releaseResult = root.querySelector('[data-release-result]');

    function showReleaseResult(text) {
      releaseResult.hidden = !text;
      releaseResult.textContent = text;
    }

    async function refreshPackages() {
      var id = ++packageLoadId;
      reload.disabled = true;
      packageStatus.hidden = false;
      packageStatus.textContent = '正在加载 ' + PLATFORMS[platform] + ' 草稿列表…';
      try {
        var result = await API.listUpdatePackages(platform);
        if (disposed || id !== packageLoadId) return;
        packages.render(result.packages);
        packageStatus.hidden = true;
      } catch (err) {
        if (disposed || id !== packageLoadId) return;
        packageStatus.textContent = '未能刷新草稿列表：' + (err.message || '请求失败') + '。请重试。';
      } finally {
        if (!disposed && id === packageLoadId) reload.disabled = busy;
      }
    }

    function refresh() {
      if (disposed || busy) return;
      confirmation.close();
      packages.invalidate();
      return Promise.all([releases.refresh(), refreshPackages()]);
    }

    function markPlatform() {
      root.querySelectorAll('[data-platform]').forEach(function (button) {
        var selected = button.dataset.platform === platform;
        button.classList.toggle('is-active', selected);
        button.setAttribute('aria-pressed', String(selected));
      });
    }

    function setBusy(value) {
      busy = value;
      root.querySelectorAll('button, input, select, textarea').forEach(function (control) { control.disabled = value; });
      root.querySelector('[data-build-preview]').disabled = value || !releases.get();
    }

    async function changeRelease(action) {
      var rollback = action.kind === 'rollback';
      showReleaseResult(rollback ? '正在回滚…' : '正在发布…');
      if (rollback) await API.rollbackUpdate(action.platform, action.manifest.version, action.expected);
      else await API.publishUpdate(action.platform, action.manifest, action.expected);
      if (disposed) return;
      if (action.kind === 'publish-import') draft.clear();
      var message = rollback ? '版本已回滚' : '版本已发布';
      showReleaseResult(message + ' · ' + action.manifest.version);
      toast(message, 'success');
    }

    async function submitUpdate(action) {
      if (disposed || busy || action.platform !== platform) return;
      var packageWrite = action.kind === 'upload' || action.kind === 'delete';
      setBusy(true);
      ++packageLoadId;
      if (!packageWrite) releases.invalidate();
      try {
        if (action.kind === 'upload') await transfer.upload(action);
        else if (action.kind === 'delete') {
          transfer.message('正在删除草稿…');
          await API.deleteUpdatePackage(action.platform, action.filename);
          transfer.message('草稿已删除。');
        } else await changeRelease(action);
      } catch (err) {
        if (!disposed && packageWrite) transfer.message(err.message || '草稿操作失败，请刷新草稿列表。');
        if (!disposed && !packageWrite) {
          var message = err.message || '请刷新当前版本后重试。';
          showReleaseResult('版本操作失败：' + message);
          toast(message, 'error');
        }
      } finally {
        if (!disposed) {
          setBusy(false);
          await (packageWrite ? refreshPackages() : refresh());
        }
      }
    }

    root.addEventListener('click', function (event) {
      var button = event.target.closest('button');
      if (!button || busy) return;
      var next = button.dataset.platform;
      if (next && next !== platform) {
        var previous = platform;
        platform = next;
        markPlatform();
        packages.switchPlatform(previous);
        transfer.message('');
        showReleaseResult('');
        draft.switchPlatform();
        return refresh();
      }
      if (button.hasAttribute('data-reload-packages')) return refreshPackages();
      packageAction(button, platform);
      if (button.hasAttribute('data-discard')) draft.clear();
      var data = releases.get();
      if (!data) return;
      if (button.hasAttribute('data-build-preview')) packages.buildPreview(data.active);
      if (button.hasAttribute('data-publish-composed') && packages.manifest()) {
        confirmation.openRelease('publish-composed', packages.manifest(), platform, data.active);
      }
      if (button.hasAttribute('data-publish') && draft.get()) {
        confirmation.openRelease('publish-import', draft.get().manifest, platform, data.active);
      }
      if (button.hasAttribute('data-rollback')) {
        confirmation.openRelease('rollback', data.releases[button.dataset.rollback].manifest, platform, data.active);
      }
    });
    markPlatform();
    packages.switchPlatform();
    return {
      refresh: refresh,
      destroy: function () {
        disposed = true;
        releases.invalidate();
        transfer.cancel();
        draft.destroy();
        confirmation.close();
        root.remove();
      }
    };
  }

  window.IrisonicUpdates = { mount: mount };
})();
