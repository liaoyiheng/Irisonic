(function () {
  'use strict';

  var API = window.IrisonicAPI;
  var V = window.IrisonicViews;
  var THEME_KEY = 'irisonic_admin_theme';
  var TAB_TITLES = { overview: '总览', users: '账号管理', groups: '分组管理', sources: '云端音源', sessions: '设备会话', updates: '版本管理' };
  var updatesView = null;

  var state = { tab: 'overview', overview: null, users: [], groups: [], sources: [], sessions: [], userSearch: '' };
  var $ = function (id) { return document.getElementById(id); };
  var el = {
    toastRoot: $('toast-root'), loginView: $('login-view'), loginCard: $('login-card'),
    loginForm: $('login-form'), loginUsername: $('login-username'), loginPassword: $('login-password'),
    togglePwdBtn: $('toggle-pwd-btn'), loginError: $('login-error'), loginSubmit: $('login-submit'),
    loginSuccess: $('login-success-overlay'), appShell: $('app-shell'), sidebar: $('sidebar'),
    sidebarBackdrop: $('sidebar-backdrop'), sidebarNav: $('sidebar-nav'), navPill: $('nav-pill'),
    mobileMenuBtn: $('mobile-menu-btn'), pageTitle: $('page-title'), refreshBtn: $('refresh-view-btn'),
    adminAvatar: $('admin-avatar'), adminName: $('admin-name'), logoutBtn: $('logout-btn'),
    viewContainer: $('view-container'), modalRoot: $('modal-root')
  };

  function findById(list, id) {
    return list.find(function (x) { return String(x.id) === String(id); });
  }

  function getTheme() {
    return document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
  }

  function applyTheme(theme, persist) {
    document.documentElement.setAttribute('data-theme', theme);
    if (persist) localStorage.setItem(THEME_KEY, theme);
    var isDark = theme === 'dark';
    document.querySelectorAll('[data-theme-toggle]').forEach(function (btn) {
      var icon = btn.querySelector('.theme-toggle-icon');
      var text = btn.querySelector('.theme-toggle-text');
      if (icon) icon.innerHTML = isDark ? V.ICONS.sun : V.ICONS.moon;
      if (text) text.textContent = isDark ? '浅色' : '深色';
    });
  }

  function initTheme() {
    applyTheme(getTheme(), false);
    document.querySelectorAll('[data-theme-toggle]').forEach(function (btn) {
      btn.addEventListener('click', function () { applyTheme(getTheme() === 'dark' ? 'light' : 'dark', true); });
    });
    var mq = window.matchMedia('(prefers-color-scheme: dark)');
    if (mq && mq.addEventListener) {
      mq.addEventListener('change', function (e) {
        if (!localStorage.getItem(THEME_KEY)) applyTheme(e.matches ? 'dark' : 'light', false);
      });
    }
  }

  function showToast(message, type) {
    var toast = document.createElement('div');
    toast.className = 'toast toast-' + (type || 'info');
    toast.innerHTML = '<span class="toast-dot"></span><span>' + V.esc(message) + '</span>';
    el.toastRoot.appendChild(toast);
    setTimeout(function () {
      toast.classList.add('is-leaving');
      setTimeout(function () { toast.remove(); }, 230);
    }, 3200);
  }

  function closeModal() {
    el.modalRoot.hidden = true;
    el.modalRoot.innerHTML = '';
  }

  function openModal(html, onMount) {
    el.modalRoot.innerHTML = html;
    el.modalRoot.hidden = false;
    el.modalRoot.querySelectorAll('[data-modal-close]').forEach(function (b) { b.addEventListener('click', closeModal); });
    if (typeof onMount === 'function') onMount(el.modalRoot);
    var first = el.modalRoot.querySelector('input:not([type="hidden"]):not([disabled]), textarea, select');
    if (first) first.focus();
  }

  function bindModalSubmit(form, handler) {
    form.addEventListener('submit', async function (e) {
      e.preventDefault();
      var btn = form.querySelector('button[type="submit"]');
      btn.disabled = true;
      try {
        await handler(new FormData(form));
        closeModal();
      } catch (err) {
        showToast((err && err.message) || '操作失败', 'error');
        btn.disabled = false;
      }
    });
  }

  function collectChecked(form, name) {
    return Array.from(form.querySelectorAll('input[name="' + name + '"]:checked')).map(function (i) { return i.value; });
  }

  function setMobileDrawer(open) {
    el.sidebar.classList.toggle('is-open', open);
    el.sidebarBackdrop.hidden = !open;
  }

  function updateNavPill() {
    var active = el.sidebarNav.querySelector('.nav-item.is-active');
    if (!active) return;
    el.navPill.style.height = active.offsetHeight + 'px';
    el.navPill.style.transform = 'translateY(' + active.offsetTop + 'px)';
  }

  function renderAdminIdentity() {
    var user = API.getUser();
    el.adminName.textContent = (user && (user.nickname || user.username)) || '管理员';
    el.adminAvatar.outerHTML = V.avatarHtml(user, 'avatar-sm').replace('<span ', '<span id="admin-avatar" ');
    el.adminAvatar = $('admin-avatar');
  }

  function renderCurrentView(keepFocus) {
    var me = API.getUser();
    var map = {
      overview: function () { return V.renderOverview(state.overview); },
      users: function () { return V.renderUsers(state.users, state.userSearch, me && me.id); },
      groups: function () { return V.renderGroups(state.groups); },
      sources: function () { return V.renderSources(state.sources, state.groups); },
      sessions: function () { return V.renderSessions(state.sessions, API.getDeviceId()); }
    };
    el.viewContainer.innerHTML = map[state.tab] ? map[state.tab]() : '';
    if (keepFocus && state.tab === 'users') {
      var input = $('user-search-input');
      if (input) { input.focus(); input.setSelectionRange(input.value.length, input.value.length); }
    }
  }

  async function ensureUsersAndGroups() {
    var jobs = [];
    if (!state.users.length) jobs.push(API.listUsers().then(function (r) { state.users = (r && r.users) || []; }));
    if (!state.groups.length) jobs.push(API.listGroups().then(function (r) { state.groups = (r && r.groups) || []; }));
    if (jobs.length) await Promise.all(jobs);
  }

  async function loadTabData(tab) {
    el.refreshBtn.classList.add('is-spinning');
    try {
      if (tab === 'updates') {
        if (!updatesView) updatesView = window.IrisonicUpdates.mount(el.viewContainer, showToast);
        await updatesView.refresh();
        return;
      }
      if (tab === 'overview') {
        state.overview = await API.getOverview();
      } else if (tab === 'users' || tab === 'groups') {
        var ug = await Promise.all([API.listUsers(), API.listGroups()]);
        state.users = (ug[0] && ug[0].users) || [];
        state.groups = (ug[1] && ug[1].groups) || [];
      } else if (tab === 'sources') {
        var sg = await Promise.all([API.listSources(), API.listGroups()]);
        state.sources = (sg[0] && sg[0].sources) || [];
        state.groups = (sg[1] && sg[1].groups) || [];
      } else if (tab === 'sessions') {
        var ss = await API.listSessions();
        state.sessions = (ss && ss.sessions) || [];
      }
      if (state.tab === tab) renderCurrentView(false);
    } catch (err) {
      showToast((err && err.message) || '加载数据失败', 'error');
    } finally {
      el.refreshBtn.classList.remove('is-spinning');
    }
  }

  function closeUpdatesView() {
    if (!updatesView) return;
    updatesView.destroy();
    updatesView = null;
  }

  function switchTab(tab) {
    if (!TAB_TITLES[tab]) return;
    if (tab !== 'updates') closeUpdatesView();
    state.tab = tab;
    el.pageTitle.textContent = TAB_TITLES[tab];
    el.sidebarNav.querySelectorAll('.nav-item').forEach(function (b) { b.classList.toggle('is-active', b.dataset.tab === tab); });
    updateNavPill();
    setMobileDrawer(false);
    loadTabData(tab);
  }

  function shakeLoginCard() {
    el.loginCard.classList.remove('is-shaking');
    void el.loginCard.offsetWidth;
    el.loginCard.classList.add('is-shaking');
  }

  function showLoginView(message) {
    closeModal();
    closeUpdatesView();
    el.appShell.hidden = true;
    el.loginView.hidden = false;
    el.loginView.classList.remove('is-exiting');
    el.loginSuccess.hidden = true;
    el.loginPassword.value = '';
    el.loginError.textContent = message || '';
    el.loginError.hidden = !message;
    el.loginUsername.focus();
  }

  function enterShell() {
    renderAdminIdentity();
    el.loginView.hidden = true;
    el.loginView.classList.remove('is-exiting');
    el.loginSuccess.hidden = true;
    el.appShell.hidden = false;
    requestAnimationFrame(updateNavPill);
    switchTab(state.tab || 'overview');
  }

  async function handleLoginSubmit(e) {
    e.preventDefault();
    var username = el.loginUsername.value.trim();
    var password = el.loginPassword.value;
    if (!username || !password) {
      el.loginError.textContent = '请输入管理员用户名和密码';
      el.loginError.hidden = false;
      return shakeLoginCard();
    }
    el.loginError.hidden = true;
    el.loginSubmit.disabled = true;
    el.loginSubmit.classList.add('is-loading');
    try {
      await API.login(username, password);
      el.loginSuccess.hidden = false;
      setTimeout(function () {
        el.loginView.classList.add('is-exiting');
        setTimeout(enterShell, 300);
      }, 540);
    } catch (err) {
      el.loginError.textContent = (err && err.message) || '登录失败，请检查账号和密码';
      el.loginError.hidden = false;
      shakeLoginCard();
    } finally {
      el.loginSubmit.disabled = false;
      el.loginSubmit.classList.remove('is-loading');
    }
  }

  async function openUserModal(user) {
    try { await ensureUsersAndGroups(); } catch (_) {}
    openModal(V.renderUserModal(user, state.groups), function (root) {
      var form = root.querySelector('#modal-form');
      bindModalSubmit(form, async function (fd) {
        var groupIds = collectChecked(form, 'group_ids');
        if (user) {
          await API.updateUser(user.id, {
            nickname: String(fd.get('nickname') || '').trim(),
            role: String(fd.get('role') || 'member'),
            group_ids: groupIds
          });
          showToast('账号信息已更新', 'success');
        } else {
          var username = String(fd.get('username') || '').trim();
          var password = String(fd.get('password') || '');
          if (!username || password.length < 6) throw new Error('请填写用户名及至少 6 位密码');
          await API.createUser({
            username: username, password: password,
            nickname: String(fd.get('nickname') || '').trim() || username,
            role: String(fd.get('role') || 'member'), enabled: true, group_ids: groupIds
          });
          showToast('成员账号已创建', 'success');
        }
        loadTabData(state.tab);
      });
    });
  }

  function openResetPwdModal(user) {
    openModal(V.renderResetPwdModal(user), function (root) {
      bindModalSubmit(root.querySelector('#modal-form'), async function (fd) {
        var pwd = String(fd.get('new_password') || '');
        if (pwd.length < 6) throw new Error('新密码至少需要 6 位');
        await API.resetPassword(user.id, pwd);
        showToast('密码已重置', 'success');
      });
    });
  }

  async function openGroupModal(group) {
    try { await ensureUsersAndGroups(); } catch (_) {}
    openModal(V.renderGroupModal(group, state.users), function (root) {
      var form = root.querySelector('#modal-form');
      bindModalSubmit(form, async function (fd) {
        var name = String(fd.get('name') || '').trim();
        if (!name) throw new Error('请输入分组名称');
        var payload = { name: name, description: String(fd.get('description') || '').trim(), member_ids: collectChecked(form, 'member_ids') };
        if (group) { await API.updateGroup(group.id, payload); showToast('分组已更新', 'success'); }
        else { await API.createGroup(payload); showToast('分组已创建', 'success'); }
        loadTabData(state.tab);
      });
    });
  }

  function extractScriptMeta(text, fileName) {
    var tag = function (k) { var m = text.match(new RegExp('@' + k + '\\s+([^\\r\\n*]+)', 'i')); return m ? m[1].trim() : ''; };
    return { name: tag('name') || (fileName ? fileName.replace(/\.js$/i, '') : ''), version: tag('version'), author: tag('author'), description: tag('description') };
  }

  async function openSourceModal(source) {
    try { await ensureUsersAndGroups(); } catch (_) {}
    openModal(V.renderSourceModal(source, state.groups), function (root) {
      var form = root.querySelector('#modal-form');
      root.querySelectorAll('.segmented').forEach(function (seg) {
        seg.addEventListener('click', function (e) {
          var btn = e.target.closest('button[data-seg-val]');
          if (!btn) return;
          seg.querySelectorAll('button').forEach(function (b) { b.classList.remove('is-active'); });
          btn.classList.add('is-active');
          var val = btn.dataset.segVal;
          if (seg.dataset.seg === 'mode') {
            form.querySelector('input[name="source_mode"]').value = val;
            root.querySelector('#source-pane-script').hidden = val !== 'script';
            root.querySelector('#source-pane-url').hidden = val !== 'url';
          } else {
            form.querySelector('input[name="scope"]').value = val;
            root.querySelector('#source-scope-groups').hidden = val !== 'group';
          }
        });
      });

      var fileInput = root.querySelector('#js-file-input');
      fileInput.addEventListener('change', function () {
        var file = fileInput.files && fileInput.files[0];
        if (!file) return;
        var reader = new FileReader();
        reader.onload = function () {
          var content = String(reader.result || '');
          form.querySelector('textarea[name="script_content"]').value = content;
          root.querySelector('#js-file-label').textContent = '已载入：' + file.name;
          var meta = extractScriptMeta(content, file.name);
          ['name', 'version', 'author', 'description'].forEach(function (k) {
            var field = form.querySelector('input[name="' + k + '"]');
            if (field && !field.value.trim() && meta[k]) field.value = meta[k];
          });
        };
        reader.readAsText(file);
      });

      bindModalSubmit(form, async function (fd) {
        var mode = String(fd.get('source_mode') || 'script');
        var scope = String(fd.get('scope') || 'global');
        var groupIds = scope === 'group' ? collectChecked(form, 'group_ids') : [];
        if (scope === 'group' && !groupIds.length) throw new Error('请至少选择一个可见分组');
        var payload = { scope: scope, group_ids: groupIds };
        ['name', 'version', 'author', 'description'].forEach(function (k) {
          var v = String(fd.get(k) || '').trim();
          if (v) payload[k] = v;
        });
        if (mode === 'url') {
          var url = String(fd.get('source_url') || '').trim();
          if (!url) throw new Error('请填写远程 .js 链接');
          payload.source_url = url;
        } else {
          var code = String(fd.get('script_content') || '');
          if (!source && !code.trim()) throw new Error('请上传或粘贴音源脚本内容');
          if (code.trim()) payload.script_content = code;
        }
        if (!source) payload.enabled = true;
        if (source) { await API.updateSource(source.id, payload); showToast('云端音源已更新', 'success'); }
        else { await API.createSource(payload); showToast('云端音源已添加', 'success'); }
        loadTabData(state.tab);
      });
    });
  }

  function openConfirm(opts, onConfirm) {
    openModal(V.renderConfirmModal(opts), function (root) {
      var okBtn = root.querySelector('#confirm-ok-btn');
      okBtn.addEventListener('click', async function () {
        okBtn.disabled = true;
        try { await onConfirm(); closeModal(); }
        catch (err) { showToast((err && err.message) || '操作失败', 'error'); okBtn.disabled = false; }
      });
    });
  }

  async function handleViewClick(e) {
    var btn = e.target.closest('[data-action]');
    if (!btn || btn.tagName === 'INPUT') return;
    var action = btn.dataset.action, id = btn.dataset.id;

    if (action === 'open-create-user') return openUserModal(null);
    if (action === 'open-create-group') return openGroupModal(null);
    if (action === 'open-create-source') return openSourceModal(null);
    if (action === 'download-backup') {
      btn.disabled = true;
      try { await API.downloadBackup(); showToast('数据库备份已开始下载', 'success'); }
      catch (err) { showToast((err && err.message) || '备份下载失败', 'error'); }
      finally { btn.disabled = false; }
      return;
    }
    if (action === 'edit-user') { var u = findById(state.users, id); if (u) openUserModal(u); return; }
    if (action === 'reset-pwd') { var ru = findById(state.users, id); if (ru) openResetPwdModal(ru); return; }
    if (action === 'delete-user') {
      var du = findById(state.users, id);
      if (!du) return;
      return openConfirm({ title: '删除账号', message: '确定永久删除账号「' + (du.nickname || du.username) + '」(@' + du.username + ') 吗？此操作不可恢复。', confirmLabel: '确认删除', danger: true }, async function () {
        await API.deleteUser(du.id); showToast('账号已删除', 'success'); loadTabData('users');
      });
    }
    if (action === 'edit-group') { var g = findById(state.groups, id); if (g) openGroupModal(g); return; }
    if (action === 'delete-group') {
      var dg = findById(state.groups, id);
      if (!dg) return;
      return openConfirm({ title: '删除分组', message: '确定删除分组「' + dg.name + '」吗？分组内成员账号不会被删除。', confirmLabel: '确认删除', danger: true }, async function () {
        await API.deleteGroup(dg.id); showToast('分组已删除', 'success'); loadTabData('groups');
      });
    }
    if (action === 'edit-source') { var s = findById(state.sources, id); if (s) openSourceModal(s); return; }
    if (action === 'refresh-source') {
      btn.disabled = true;
      try { await API.refreshSource(id); showToast('已从远程链接拉取最新脚本', 'success'); loadTabData('sources'); }
      catch (err) { showToast((err && err.message) || '远程拉取失败', 'error'); btn.disabled = false; }
      return;
    }
    if (action === 'delete-source') {
      var ds = findById(state.sources, id);
      if (!ds) return;
      return openConfirm({ title: '删除云端音源', message: '确定删除云端音源「' + (ds.name || ds.id) + '」吗？', confirmLabel: '确认删除', danger: true }, async function () {
        await API.deleteSource(ds.id); showToast('云端音源已删除', 'success'); loadTabData('sources');
      });
    }
    if (action === 'kick-session') {
      var ss = findById(state.sessions, id);
      btn.disabled = true;
      try {
        await API.deleteSession(id);
        showToast('已将该设备踢下线', 'success');
        if (ss && ss.device_id === API.getDeviceId()) { API.clearAuth(); return showLoginView('当前控制台会话已被下线，请重新登录'); }
        loadTabData('sessions');
      } catch (err) { showToast((err && err.message) || '踢下线失败', 'error'); btn.disabled = false; }
    }
  }

  async function handleViewChange(e) {
    var input = e.target;
    if (!input || input.tagName !== 'INPUT') return;
    var action = input.dataset.action, id = input.dataset.id, next = input.checked;
    if (action !== 'toggle-user' && action !== 'toggle-source') return;
    input.disabled = true;
    try {
      if (action === 'toggle-user') {
        await API.updateUser(id, { enabled: next });
        var u = findById(state.users, id); if (u) u.enabled = next;
        showToast(next ? '已启用该账号' : '已禁用该账号', 'success');
      } else {
        await API.updateSource(id, { enabled: next });
        var s = findById(state.sources, id); if (s) s.enabled = next;
        showToast(next ? '已启用该音源' : '已停用该音源', 'success');
      }
    } catch (err) {
      input.checked = !next;
      showToast((err && err.message) || '状态更新失败', 'error');
    } finally {
      input.disabled = false;
    }
  }

  function bindEvents() {
    el.loginForm.addEventListener('submit', handleLoginSubmit);
    el.togglePwdBtn.addEventListener('click', function () {
      el.loginPassword.type = el.loginPassword.type === 'password' ? 'text' : 'password';
    });
    el.sidebarNav.addEventListener('click', function (e) {
      var btn = e.target.closest('.nav-item[data-tab]');
      if (btn) switchTab(btn.dataset.tab);
    });
    el.mobileMenuBtn.addEventListener('click', function () { setMobileDrawer(true); });
    el.sidebarBackdrop.addEventListener('click', function () { setMobileDrawer(false); });
    el.refreshBtn.addEventListener('click', function () { loadTabData(state.tab); });
    el.logoutBtn.addEventListener('click', async function () {
      await API.logout(); showToast('已退出登录', 'info'); showLoginView('');
    });
    el.viewContainer.addEventListener('click', handleViewClick);
    el.viewContainer.addEventListener('change', handleViewChange);
    el.viewContainer.addEventListener('input', function (e) {
      if (e.target && e.target.id === 'user-search-input') { state.userSearch = e.target.value; renderCurrentView(true); }
    });
    el.modalRoot.addEventListener('click', function (e) { if (e.target === el.modalRoot) closeModal(); });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && !el.modalRoot.hidden) closeModal(); });
    window.addEventListener('resize', updateNavPill);
    API.setAuthExpiredHandler(function (err) {
      var msg = (err && err.message) || '登录已过期，请重新登录';
      showToast(msg, 'error'); showLoginView(msg);
    });
  }

  initTheme();
  bindEvents();
  if (API.isAuthenticated() && API.getUser().role === 'admin') enterShell();
  else { API.clearAuth(); showLoginView(''); }
})();
