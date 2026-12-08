(function () {
  'use strict';

  function esc(val) {
    if (val === null || val === undefined) return '';
    return String(val)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function safeUrl(url) {
    if (!url || typeof url !== 'string') return '';
    var trimmed = url.trim();
    if (/^(https?:\/\/|\/)/i.test(trimmed)) return esc(trimmed);
    return '';
  }

  function formatBytes(bytes) {
    var n = Number(bytes) || 0;
    if (n < 1024) return n + ' B';
    if (n < 1024 * 1024) return (n / 1024).toFixed(1) + ' KB';
    if (n < 1024 * 1024 * 1024) return (n / (1024 * 1024)).toFixed(2) + ' MB';
    return (n / (1024 * 1024 * 1024)).toFixed(2) + ' GB';
  }

  function parseTimestamp(ts) {
    if (ts === null || ts === undefined || ts === '') return null;
    if (typeof ts === 'number') {
      return new Date(ts < 1e12 ? ts * 1000 : ts);
    }
    var num = Number(ts);
    if (!Number.isNaN(num) && /^\d+$/.test(String(ts).trim())) {
      return new Date(num < 1e12 ? num * 1000 : num);
    }
    var d = new Date(ts);
    return Number.isNaN(d.getTime()) ? null : d;
  }

  function formatRelativeTime(ts) {
    var d = parseTimestamp(ts);
    if (!d) return '未知';
    var diffSec = Math.floor((Date.now() - d.getTime()) / 1000);
    if (diffSec < 45) return '刚刚';
    if (diffSec < 3600) return Math.floor(diffSec / 60) + ' 分钟前';
    if (diffSec < 86400) return Math.floor(diffSec / 3600) + ' 小时前';
    if (diffSec < 86400 * 30) return Math.floor(diffSec / 86400) + ' 天前';
    return d.toLocaleDateString('zh-CN');
  }

  function avatarHtml(user, extraClass) {
    var cls = 'avatar-chip' + (extraClass ? ' ' + extraClass : '');
    var label = (user && (user.nickname || user.username)) || '?';
    var initial = esc(label.trim().charAt(0).toUpperCase() || '?');
    var src = safeUrl(user && user.avatar_url);
    if (src) {
      return '<span class="' + cls + '"><img src="' + src + '" alt="' + esc(label) + '"></span>';
    }
    return '<span class="' + cls + '">' + initial + '</span>';
  }

  var ICONS = {
    sun: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41"/></svg>',
    moon: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>',
    search: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>',
    plus: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',
    users: '<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>',
    folder: '<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/></svg>',
    activity: '<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M22 12h-4l-3 9L9 3l-3 9H2"/></svg>',
    music: '<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>',
    share: '<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="18" cy="5" r="3"/><circle cx="6" cy="12" r="3"/><circle cx="18" cy="19" r="3"/><path d="m8.59 13.51 6.83 3.98M15.41 6.51l-6.82 3.98"/></svg>',
    db: '<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M3 5v14c0 1.66 4.03 3 9 3s9-1.34 9-3V5"/><path d="M3 12c0 1.66 4.03 3 9 3s9-1.34 9-3"/></svg>',
    download: '<svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>',
    refresh: '<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><path d="M21 3v6h-6"/></svg>',
    close: '<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M18 6 6 18M6 6l12 12"/></svg>'
  };

  function renderOverview(data) {
    var d = data || {};
    var cards = [
      { label: '账号总数', val: d.users_total || 0, sub: '已启用 ' + (d.users_enabled || 0) + ' 个', icon: ICONS.users, tone: '' },
      { label: '成员分组', val: d.groups_total || 0, sub: '支持多分组权限分配', icon: ICONS.folder, tone: 'tone-info' },
      { label: '在线连接', val: d.online_connections || 0, sub: '活跃设备会话 ' + (d.active_sessions || 0) + ' 台', icon: ICONS.activity, tone: 'tone-success' },
      { label: '云端音源', val: d.sources_total || 0, sub: '当前启用 ' + (d.sources_enabled || 0) + ' 个', icon: ICONS.music, tone: '' },
      { label: '历史分享', val: d.shares_total || 0, sub: '成员间累计分享记录', icon: ICONS.share, tone: 'tone-warning' },
      { label: '数据库体积', val: formatBytes(d.db_size_bytes || 0), sub: 'SQLite 持久化存储', icon: ICONS.db, tone: 'tone-info' }
    ];

    var gridHtml = cards.map(function (c) {
      return (
        '<div class="glass-card kpi-card">' +
          '<div class="kpi-head"><span>' + esc(c.label) + '</span><span class="kpi-icon ' + c.tone + '">' + c.icon + '</span></div>' +
          '<div class="kpi-value">' + esc(c.val) + '</div>' +
          '<div class="kpi-sub">' + esc(c.sub) + '</div>' +
        '</div>'
      );
    }).join('');

    return (
      '<div class="view-stage">' +
        '<div class="kpi-grid">' + gridHtml + '</div>' +
        '<section class="glass-card section-card">' +
          '<div class="section-head"><h3 class="section-title">快捷操作</h3></div>' +
          '<div class="quick-actions">' +
            '<button type="button" class="btn btn-accent" data-action="open-create-user">' + ICONS.plus + '<span>新建成员</span></button>' +
            '<button type="button" class="btn" data-action="open-create-group">' + ICONS.folder + '<span>新建分组</span></button>' +
            '<button type="button" class="btn" data-action="open-create-source">' + ICONS.music + '<span>添加音源</span></button>' +
            '<button type="button" class="btn btn-soft" data-action="download-backup">' + ICONS.download + '<span>下载数据库备份</span></button>' +
          '</div>' +
        '</section>' +
      '</div>'
    );
  }

  function renderUsers(users, query, currentUserId) {
    var q = (query || '').trim().toLowerCase();
    var list = (users || []).filter(function (u) {
      if (!q) return true;
      return (u.username || '').toLowerCase().indexOf(q) !== -1 ||
        (u.nickname || '').toLowerCase().indexOf(q) !== -1;
    });

    var rows = list.map(function (u) {
      var isSelf = currentUserId && String(u.id) === String(currentUserId);
      var groupPills = (u.groups && u.groups.length)
        ? u.groups.map(function (g) { return '<span class="badge">' + esc(g.name) + '</span>'; }).join('')
        : '<span class="mono-sub">未分组</span>';
      var roleBadge = u.role === 'admin'
        ? '<span class="badge badge-accent">管理员</span>'
        : '<span class="badge">成员</span>';

      return (
        '<tr>' +
          '<td><div class="user-cell">' + avatarHtml(u) +
            '<div class="user-meta">' +
              '<span class="user-nick">' + esc(u.nickname || u.username) + (isSelf ? ' <span class="badge badge-info">当前</span>' : '') + '</span>' +
              '<span class="user-handle">@' + esc(u.username) + '</span>' +
            '</div>' +
          '</div></td>' +
          '<td>' + roleBadge + '</td>' +
          '<td><div class="pill-list">' + groupPills + '</div></td>' +
          '<td class="num-cell">' + esc(u.session_count || 0) + ' 台</td>' +
          '<td><label class="switch" title="' + (isSelf ? '不可禁用当前管理员' : '启用或禁用账号') + '">' +
            '<input type="checkbox" data-action="toggle-user" data-id="' + esc(u.id) + '"' + (u.enabled ? ' checked' : '') + (isSelf ? ' disabled' : '') + '>' +
            '<span class="switch-track"></span>' +
          '</label></td>' +
          '<td style="text-align:right"><div class="row-actions">' +
            '<button type="button" class="btn btn-sm" data-action="edit-user" data-id="' + esc(u.id) + '">编辑</button>' +
            '<button type="button" class="btn btn-sm" data-action="reset-pwd" data-id="' + esc(u.id) + '">重置密码</button>' +
            '<button type="button" class="btn btn-sm btn-danger" data-action="delete-user" data-id="' + esc(u.id) + '"' + (isSelf ? ' disabled title="不能删除当前登录账号"' : '') + '>删除</button>' +
          '</div></td>' +
        '</tr>'
      );
    }).join('');

    var body = list.length
      ? '<div class="table-wrap"><table class="data-table"><thead><tr>' +
          '<th>账号</th><th>角色</th><th>所属分组</th><th>活跃设备</th><th>启用</th><th style="text-align:right">操作</th>' +
        '</tr></thead><tbody>' + rows + '</tbody></table></div>'
      : '<div class="empty-state"><strong>暂无匹配账号</strong><p>可以调整搜索关键词，或点击右上角新建成员账号。</p></div>';

    return (
      '<div class="view-stage">' +
        '<div class="view-toolbar">' +
          '<div class="search-box">' + ICONS.search +
            '<input type="search" id="user-search-input" placeholder="搜索用户名或昵称..." value="' + esc(query || '') + '">' +
          '</div>' +
          '<button type="button" class="btn btn-accent" data-action="open-create-user">' + ICONS.plus + '<span>新建成员</span></button>' +
        '</div>' +
        '<div class="glass-card">' + body + '</div>' +
      '</div>'
    );
  }

  function renderGroups(groups) {
    var list = groups || [];
    var content = list.length
      ? '<div class="group-grid">' + list.map(function (g) {
          var members = g.members || [];
          var chips = members.length
            ? members.map(function (m) {
                return '<span class="member-chip">' + avatarHtml(m, 'avatar-sm') + '<span>' + esc(m.nickname || m.username) + '</span></span>';
              }).join('')
            : '<span class="mono-sub">暂无成员</span>';
          return (
            '<article class="glass-card group-card">' +
              '<div class="group-card-head">' +
                '<div><h3 class="group-title">' + esc(g.name) + '</h3>' +
                  '<p class="group-desc">' + esc(g.description || '未设置分组说明') + '</p></div>' +
                '<span class="badge badge-info">' + esc(members.length) + ' 人</span>' +
              '</div>' +
              '<div class="member-chips">' + chips + '</div>' +
              '<div class="group-card-foot">' +
                '<span class="mono-sub">创建于 ' + esc(formatRelativeTime(g.created_at)) + '</span>' +
                '<div class="row-actions">' +
                  '<button type="button" class="btn btn-sm" data-action="edit-group" data-id="' + esc(g.id) + '">编辑</button>' +
                  '<button type="button" class="btn btn-sm btn-danger" data-action="delete-group" data-id="' + esc(g.id) + '">删除</button>' +
                '</div>' +
              '</div>' +
            '</article>'
          );
        }).join('') + '</div>'
      : '<div class="glass-card empty-state"><strong>还没有成员分组</strong><p>创建分组后可按组下发指定云端音源，成员可同时加入多个分组。</p></div>';

    return (
      '<div class="view-stage">' +
        '<div class="view-toolbar">' +
          '<span class="badge">共 ' + esc(list.length) + ' 个分组</span>' +
          '<button type="button" class="btn btn-accent" data-action="open-create-group">' + ICONS.plus + '<span>新建分组</span></button>' +
        '</div>' +
        content +
      '</div>'
    );
  }

  function formatVersion(version) {
    if (!version) return '';
    var v = String(version).trim();
    if (!v) return '';
    return /^v/i.test(v) ? v : ('v' + v);
  }

  function renderSources(sources, groups) {
    var groupMap = {};
    (groups || []).forEach(function (g) { groupMap[g.id] = g.name; });
    var list = sources || [];

    var rows = list.map(function (s) {
      var scopeHtml = s.scope === 'group'
        ? ((s.group_ids && s.group_ids.length)
            ? s.group_ids.map(function (gid) { return '<span class="badge badge-info">' + esc(groupMap[gid] || gid) + '</span>'; }).join('')
            : '<span class="badge badge-warning">未指定分组</span>')
        : '<span class="badge badge-success">全局可用</span>';

      var refreshBtn = s.source_url
        ? '<button type="button" class="btn btn-sm" data-action="refresh-source" data-id="' + esc(s.id) + '" title="从远程 URL 重新拉取">' + ICONS.refresh + '<span>拉取</span></button>'
        : '';

      var nameText = s.name || '未命名音源';
      var verText = formatVersion(s.version);
      var authorText = s.author ? ('作者：' + s.author) : (s.description || '无说明');

      return (
        '<tr>' +
          '<td><div class="user-meta source-meta">' +
            '<div class="source-title-row">' +
              '<span class="user-nick" title="' + esc(nameText) + '">' + esc(nameText) + '</span>' +
              (verText ? '<span class="badge" title="' + esc(verText) + '">' + esc(verText) + '</span>' : '') +
            '</div>' +
            '<span class="user-handle" title="' + esc(authorText) + '">' + esc(authorText) + '</span>' +
            (s.source_url ? '<span class="mono-sub" title="' + esc(s.source_url) + '">远程：' + esc(s.source_url) + '</span>' : '') +
          '</div></td>' +
          '<td class="num-cell">' + esc(formatBytes(s.script_size || 0)) + '</td>' +
          '<td><div class="pill-list">' + scopeHtml + '</div></td>' +
          '<td class="num-cell">' + esc(formatRelativeTime(s.updated_at)) + '</td>' +
          '<td><label class="switch" title="启用或停用云端音源">' +
            '<input type="checkbox" data-action="toggle-source" data-id="' + esc(s.id) + '"' + (s.enabled ? ' checked' : '') + '>' +
            '<span class="switch-track"></span>' +
          '</label></td>' +
          '<td style="text-align:right"><div class="row-actions">' +
            refreshBtn +
            '<button type="button" class="btn btn-sm" data-action="edit-source" data-id="' + esc(s.id) + '">编辑</button>' +
            '<button type="button" class="btn btn-sm btn-danger" data-action="delete-source" data-id="' + esc(s.id) + '">删除</button>' +
          '</div></td>' +
        '</tr>'
      );
    }).join('');

    var body = list.length
      ? '<div class="table-wrap"><table class="data-table sources-table"><colgroup>' +
          '<col class="col-source-info"><col class="col-source-size"><col class="col-source-scope">' +
          '<col class="col-source-time"><col class="col-source-enabled"><col class="col-source-actions">' +
        '</colgroup><thead><tr>' +
          '<th>音源脚本</th><th>大小</th><th>分发范围</th><th>更新时间</th><th>启用</th><th style="text-align:right">操作</th>' +
        '</tr></thead><tbody>' + rows + '</tbody></table></div>'
      : '<div class="empty-state"><strong>暂无云端音源</strong><p>支持直接上传或粘贴本地 .js 音源脚本，或填写远程脚本链接自动拉取。</p></div>';

    return (
      '<div class="view-stage">' +
        '<div class="view-toolbar">' +
          '<span class="badge">共 ' + esc(list.length) + ' 个音源</span>' +
          '<button type="button" class="btn btn-accent" data-action="open-create-source">' + ICONS.plus + '<span>添加音源</span></button>' +
        '</div>' +
        '<div class="glass-card">' + body + '</div>' +
      '</div>'
    );
  }

  function platformBadge(platform) {
    var p = (platform || '').toLowerCase();
    if (p.indexOf('win') !== -1) return '<span class="badge badge-info">Windows</span>';
    if (p.indexOf('android') !== -1) return '<span class="badge badge-success">Android</span>';
    if (p.indexOf('web') !== -1) return '<span class="badge badge-accent">Web</span>';
    if (p.indexOf('mac') !== -1 || p.indexOf('ios') !== -1) return '<span class="badge">' + esc(platform) + '</span>';
    return '<span class="badge">' + esc(platform || '未知') + '</span>';
  }

  function renderSessions(sessions, currentDeviceId) {
    var list = sessions || [];
    var rows = list.map(function (s) {
      var isCurrent = currentDeviceId && s.device_id === currentDeviceId;
      return (
        '<tr>' +
          '<td><div class="user-cell">' + avatarHtml({ username: s.username, nickname: s.nickname }) +
            '<div class="user-meta">' +
              '<span class="user-nick">' + esc(s.nickname || s.username) + '</span>' +
              '<span class="user-handle">@' + esc(s.username) + '</span>' +
            '</div>' +
          '</div></td>' +
          '<td>' + platformBadge(s.platform) + '</td>' +
          '<td><div class="user-meta">' +
            '<span class="user-nick">' + esc(s.device_name || '未命名设备') + (isCurrent ? ' <span class="badge badge-info">本机</span>' : '') + '</span>' +
            '<span class="mono-sub">' + esc(s.device_id || '') + '</span>' +
          '</div></td>' +
          '<td class="num-cell"><span class="mono-sub" title="' + esc(s.last_ip || '') + '">' + esc(s.last_ip || '未知') + '</span></td>' +
          '<td class="num-cell">' + esc(formatRelativeTime(s.last_active_at || s.created_at)) + '</td>' +
          '<td style="text-align:right">' +
            '<button type="button" class="btn btn-sm btn-danger" data-action="kick-session" data-id="' + esc(s.id) + '">踢下线</button>' +
          '</td>' +
        '</tr>'
      );
    }).join('');

    var body = list.length
      ? '<div class="table-wrap"><table class="data-table"><thead><tr>' +
          '<th>所属账号</th><th>平台</th><th>设备名称</th><th>IP 地址</th><th>最近活跃</th><th style="text-align:right">操作</th>' +
        '</tr></thead><tbody>' + rows + '</tbody></table></div>'
      : '<div class="empty-state"><strong>暂无活跃设备会话</strong><p>成员在桌面端、移动端或网页端登录后会在此显示。</p></div>';

    return (
      '<div class="view-stage">' +
        '<div class="view-toolbar">' +
          '<span class="badge">当前活跃会话 ' + esc(list.length) + ' 台</span>' +
        '</div>' +
        '<div class="glass-card">' + body + '</div>' +
      '</div>'
    );
  }

  function modalFrame(title, bodyHtml, footHtml, large) {
    return (
      '<div class="modal-dialog' + (large ? ' modal-lg' : '') + '" role="dialog" aria-modal="true">' +
        '<div class="modal-head">' +
          '<h3 class="modal-title">' + esc(title) + '</h3>' +
          '<button type="button" class="icon-btn" data-modal-close aria-label="关闭">' + ICONS.close + '</button>' +
        '</div>' +
        bodyHtml + footHtml +
      '</div>'
    );
  }

  function renderUserModal(user, groups) {
    var isEdit = !!user;
    var selectedIds = {};
    if (user && user.groups) user.groups.forEach(function (g) { selectedIds[g.id] = true; });
    var groupChecks = (groups || []).length
      ? '<div class="check-grid">' + groups.map(function (g) {
          return '<label class="check-pill"><input type="checkbox" name="group_ids" value="' + esc(g.id) + '"' + (selectedIds[g.id] ? ' checked' : '') + '><span>' + esc(g.name) + '</span></label>';
        }).join('') + '</div>'
      : '<span class="field-hint">暂无可选分组，可稍后在分组管理中配置。</span>';

    var formBody =
      '<form id="modal-form"><div class="modal-body">' +
        (!isEdit
          ? '<div class="field-row">' +
              '<div class="field"><label>用户名 *</label><input name="username" type="text" required placeholder="例如 alice"></div>' +
              '<div class="field"><label>初始密码 *</label><input name="password" type="password" required minlength="6" placeholder="至少 6 位"></div>' +
            '</div>'
          : '<div class="field"><label>用户名</label><input type="text" value="@' + esc(user.username) + '" disabled></div>') +
        '<div class="field-row">' +
          '<div class="field"><label>昵称</label><input name="nickname" type="text" value="' + esc(user ? user.nickname : '') + '" placeholder="展示名称"></div>' +
          '<div class="field"><label>角色</label><select name="role">' +
            '<option value="member"' + (!user || user.role !== 'admin' ? ' selected' : '') + '>普通成员 (member)</option>' +
            '<option value="admin"' + (user && user.role === 'admin' ? ' selected' : '') + '>管理员 (admin)</option>' +
          '</select></div>' +
        '</div>' +
        '<div class="field"><label>所属分组（可多选）</label>' + groupChecks + '</div>' +
      '</div>' +
      '<div class="modal-foot">' +
        '<button type="button" class="btn" data-modal-close>取消</button>' +
        '<button type="submit" class="btn btn-accent">' + (isEdit ? '保存更改' : '创建账号') + '</button>' +
      '</div></form>';

    return modalFrame(isEdit ? '编辑账号' : '新建成员账号', formBody, '', false);
  }

  function renderResetPwdModal(user) {
    var body =
      '<form id="modal-form"><div class="modal-body">' +
        '<p style="margin:0 0 14px;color:var(--text-secondary)">为 <strong>' + esc(user.nickname || user.username) + '</strong> (@' + esc(user.username) + ') 设置新密码。</p>' +
        '<div class="field"><label>新密码 *</label><input name="new_password" type="password" required minlength="6" placeholder="请输入至少 6 位新密码"></div>' +
      '</div>' +
      '<div class="modal-foot">' +
        '<button type="button" class="btn" data-modal-close>取消</button>' +
        '<button type="submit" class="btn btn-accent">确认重置</button>' +
      '</div></form>';
    return modalFrame('重置账号密码', body, '', false);
  }

  function renderGroupModal(group, users) {
    var isEdit = !!group;
    var memberMap = {};
    if (group && group.member_ids) group.member_ids.forEach(function (id) { memberMap[id] = true; });
    var userChecks = (users || []).length
      ? '<div class="check-grid">' + users.map(function (u) {
          return '<label class="check-pill"><input type="checkbox" name="member_ids" value="' + esc(u.id) + '"' + (memberMap[u.id] ? ' checked' : '') + '><span>' + esc(u.nickname || u.username) + '</span></label>';
        }).join('') + '</div>'
      : '<span class="field-hint">暂无成员账号。</span>';

    var body =
      '<form id="modal-form"><div class="modal-body">' +
        '<div class="field"><label>分组名称 *</label><input name="name" type="text" required value="' + esc(group ? group.name : '') + '" placeholder="例如 家庭成员 / 无损音源组"></div>' +
        '<div class="field"><label>分组说明</label><input name="description" type="text" value="' + esc(group ? group.description : '') + '" placeholder="可选描述"></div>' +
        '<div class="field"><label>分组成员（一位成员可加入多个分组）</label>' + userChecks + '</div>' +
      '</div>' +
      '<div class="modal-foot">' +
        '<button type="button" class="btn" data-modal-close>取消</button>' +
        '<button type="submit" class="btn btn-accent">' + (isEdit ? '保存分组' : '创建分组') + '</button>' +
      '</div></form>';
    return modalFrame(isEdit ? '编辑分组' : '新建分组', body, '', false);
  }

  function renderSourceModal(source, groups) {
    var isEdit = !!source;
    var mode = (source && source.source_url) ? 'url' : 'script';
    var scope = (source && source.scope === 'group') ? 'group' : 'global';
    var selectedGroups = {};
    if (source && source.group_ids) source.group_ids.forEach(function (id) { selectedGroups[id] = true; });
    var groupChecks = (groups || []).length
      ? '<div class="check-grid">' + groups.map(function (g) {
          return '<label class="check-pill"><input type="checkbox" name="group_ids" value="' + esc(g.id) + '"' + (selectedGroups[g.id] ? ' checked' : '') + '><span>' + esc(g.name) + '</span></label>';
        }).join('') + '</div>'
      : '<span class="field-hint">暂无分组，请先在分组管理中创建。</span>';

    var body =
      '<form id="modal-form"><div class="modal-body">' +
        '<div class="segmented" data-seg="mode">' +
          '<button type="button" data-seg-val="script" class="' + (mode === 'script' ? 'is-active' : '') + '">上传 / 粘贴本地脚本</button>' +
          '<button type="button" data-seg-val="url" class="' + (mode === 'url' ? 'is-active' : '') + '">远程 .js 链接</button>' +
        '</div>' +
        '<input type="hidden" name="source_mode" value="' + mode + '">' +
        '<div id="source-pane-script"' + (mode !== 'script' ? ' hidden' : '') + '>' +
          '<div class="file-drop">' +
            '<span id="js-file-label">' + (isEdit ? '留空脚本框将保留现有内容，也可选择新 .js 文件替换' : '支持选择本地 .js 音源脚本文件') + '</span>' +
            '<label class="btn btn-sm">选择 .js 文件<input type="file" id="js-file-input" accept=".js,text/javascript,application/javascript" hidden></label>' +
          '</div>' +
          '<div class="field"><label>脚本内容' + (isEdit ? '（留空则不覆盖）' : ' *') + '</label>' +
            '<textarea name="script_content" class="code-area" placeholder="// 粘贴或通过上方按钮导入 LX Music 音源脚本 (.js)"></textarea>' +
          '</div>' +
        '</div>' +
        '<div id="source-pane-url"' + (mode !== 'url' ? ' hidden' : '') + '>' +
          '<div class="field"><label>远程脚本 URL *</label>' +
            '<input name="source_url" type="url" value="' + esc(source ? source.source_url : '') + '" placeholder="https://example.com/music-source.js">' +
          '</div>' +
        '</div>' +
        '<div class="field-row">' +
          '<div class="field"><label>名称（可留空自动解析）</label><input name="name" type="text" value="' + esc(source ? source.name : '') + '" placeholder="音源名称"></div>' +
          '<div class="field"><label>版本</label><input name="version" type="text" value="' + esc(source ? source.version : '') + '" placeholder="例如 1.0.0"></div>' +
        '</div>' +
        '<div class="field-row">' +
          '<div class="field"><label>作者</label><input name="author" type="text" value="' + esc(source ? source.author : '') + '" placeholder="可选"></div>' +
          '<div class="field"><label>简介</label><input name="description" type="text" value="' + esc(source ? source.description : '') + '" placeholder="可选说明"></div>' +
        '</div>' +
        '<div class="field"><label>可见范围</label>' +
          '<div class="segmented" data-seg="scope">' +
            '<button type="button" data-seg-val="global" class="' + (scope === 'global' ? 'is-active' : '') + '">全部成员</button>' +
            '<button type="button" data-seg-val="group" class="' + (scope === 'group' ? 'is-active' : '') + '">指定分组</button>' +
          '</div>' +
          '<input type="hidden" name="scope" value="' + scope + '">' +
          '<div id="source-scope-groups"' + (scope !== 'group' ? ' hidden' : '') + '>' + groupChecks + '</div>' +
        '</div>' +
      '</div>' +
      '<div class="modal-foot">' +
        '<button type="button" class="btn" data-modal-close>取消</button>' +
        '<button type="submit" class="btn btn-accent">' + (isEdit ? '保存音源' : '添加音源') + '</button>' +
      '</div></form>';

    return modalFrame(isEdit ? '编辑云端音源' : '添加云端音源', body, '', true);
  }

  function renderConfirmModal(opts) {
    var body = '<div class="modal-body"><p style="margin:0;color:var(--text-secondary)">' + esc(opts.message) + '</p></div>';
    var foot =
      '<div class="modal-foot">' +
        '<button type="button" class="btn" data-modal-close>取消</button>' +
        '<button type="button" id="confirm-ok-btn" class="btn ' + (opts.danger ? 'btn-danger-solid' : 'btn-accent') + '">' + esc(opts.confirmLabel || '确认') + '</button>' +
      '</div>';
    return modalFrame(opts.title || '确认操作', body, foot, false);
  }

  window.IrisonicViews = {
    esc: esc,
    ICONS: ICONS,
    avatarHtml: avatarHtml,
    renderOverview: renderOverview,
    renderUsers: renderUsers,
    renderGroups: renderGroups,
    renderSources: renderSources,
    renderSessions: renderSessions,
    renderUserModal: renderUserModal,
    renderResetPwdModal: renderResetPwdModal,
    renderGroupModal: renderGroupModal,
    renderSourceModal: renderSourceModal,
    renderConfirmModal: renderConfirmModal
  };
})();
