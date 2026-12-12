import { dictionary } from './copy.mjs';

const config = JSON.parse(document.querySelector('#site-config').textContent);
const validLanguage = value => ['ru', 'en'].includes(value);
const queryLanguage = new URL(location.href).searchParams.get('lang');
let storedLanguage;
try { storedLanguage = localStorage.getItem('trackit-language'); } catch {}
let language = validLanguage(queryLanguage) ? queryLanguage : validLanguage(storedLanguage) ? storedLanguage : config.language;
let story = 'capture';
let view = 'board';
let dialogPlatform = null;
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
const $ = selector => document.querySelector(selector);
const $$ = selector => [...document.querySelectorAll(selector)];
const icon = name => { const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); const use = document.createElementNS('http://www.w3.org/2000/svg', 'use'); use.setAttribute('href', '#i-' + name); svg.append(use); return svg; };

function translate(nextLanguage, persist = false) {
  language = validLanguage(nextLanguage) ? nextLanguage : 'en';
  const t = dictionary(language);
  document.documentElement.lang = language;
  document.title = t.title;
  $('meta[name="description"]').content = t.description;
  $('meta[property="og:title"]').content = t.title;
  $('meta[property="og:description"]').content = t.description;
  $$('[data-i18n]').forEach(node => { if (t[node.dataset.i18n]) node.textContent = t[node.dataset.i18n]; });
  $$('[data-placeholder-i18n]').forEach(node => { node.placeholder = t[node.dataset.placeholderI18n]; });
  $$('[data-aria-i18n]').forEach(node => { node.setAttribute('aria-label', t[node.dataset.ariaI18n]); });
  $$('[data-language]').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.language === language)));
  $$('.phone-week>span').forEach((node, index) => { node.firstChild.textContent = (language === 'ru' ? ['П','В','С','Ч','П'] : ['M','T','W','T','F'])[index]; });
  setStory(story, false);
  setView(view, false);
  if (dialogPlatform) updateDialog(dialogPlatform);
  if ($('#capture-success').textContent) $('#capture-success').textContent = t.trySaved;
  const available = ['mac', 'ios'].every(platform => config.downloads[platform]);
  $('.release-notice').hidden = available;
  if (config.downloads.mac && !config.downloads.ios) $('.release-notice').textContent = t.macReadyNotice;
  if (config.macRelease?.version && config.downloads.mac === '/downloads/TrackIt-macOS.dmg') $('[data-i18n="downloadMeta"]').textContent += ' · v' + config.macRelease.version;
  $('.mac-beta-note').hidden = config.downloads.mac !== '/downloads/TrackIt-macOS.dmg';
  if (persist) {
    try { localStorage.setItem('trackit-language', language); } catch {}
    document.cookie = `trackit-language=${language}; Path=/; Max-Age=31536000; SameSite=Lax${location.protocol === 'https:' ? '; Secure' : ''}`;
    const url = new URL(location.href);
    url.searchParams.set('lang', language);
    history.replaceState(null, '', url);
  }
}

function animateContent(element) {
  if (reducedMotion.matches || !element.animate) return;
  element.animate([{ opacity: 0, transform: 'translateY(7px)' }, { opacity: 1, transform: 'none' }], { duration: 220, easing: 'cubic-bezier(.2,.7,.3,1)' });
}
function setStory(value, animate = true) {
  story = value;
  const t = dictionary(language);
  $$('.story-tabs button').forEach(button => { const selected = button.dataset.story === story; button.setAttribute('aria-selected', String(selected)); button.tabIndex = selected ? 0 : -1; });
  $('#story-title').textContent = t[story + 'Title'];
  $('#story-description').textContent = t[story + 'Text'];
  $('#story-panel').setAttribute('aria-labelledby', 'tab-' + story);
  $('.story-visual').dataset.step = story;
  ['capture', 'organize', 'plan'].forEach(step => $('#' + step + '-visual').hidden = step !== story);
  const shortcut = $('.story-shortcut');
  shortcut.querySelector('span').textContent = story === 'capture' ? t.shortcutNew : story === 'organize' ? t.featureProjects : t.shortcutPlan;
  shortcut.querySelector('kbd').textContent = story === 'capture' ? '⌘ T' : story === 'organize' ? '⌘ ⇧ P' : '⌘ P';
  if (animate) { animateContent($('#story-panel')); animateContent($('#' + story + '-visual')); }
}
function setView(value, animate = true) {
  view = value;
  $('#hero-board').hidden = view !== 'board';
  $('#hero-calendar').hidden = view !== 'calendar';
  $('#demo-view-heading').textContent = dictionary(language)[view];
  $('.demo-heading>div>p').hidden = view !== 'board';
  $$('[data-view]').forEach(button => { const selected = button.dataset.view === view; button.setAttribute('aria-pressed', String(selected)); button.setAttribute('aria-label', dictionary(language)[button.dataset.view]); if (button.closest('.sidebar-items')) button.classList.toggle('selected', selected); else button.classList.toggle('active', selected); });
  if (animate) animateContent($('#hero-' + view));
}

function wireTask(card) {
  const button = card.querySelector('.complete-circle');
  button.addEventListener('click', () => {
    if (button.disabled) return;
    button.disabled = true;
    button.classList.add('checked');
    button.append(icon('check'));
    card.classList.add('is-completing');
    $('#hero-demo-status').textContent = dictionary(language).allDone;
    setTimeout(() => {
      const nextPositions = new Map($$('.demo-tasks>.task-card').map(node => [node, node.getBoundingClientRect()]));
      card.remove();
      nextPositions.forEach((old, node) => {
        if (!node.isConnected || reducedMotion.matches) return;
        const delta = old.top - node.getBoundingClientRect().top;
        if (delta) node.animate([{transform:`translateY(${delta}px)`},{transform:'none'}],{duration:220,easing:'cubic-bezier(.2,.7,.3,1)'});
      });
      updateCounts();
    }, reducedMotion.matches ? 0 : 420);
  });
}
function updateCounts() {
  $$('.demo-column').forEach(column => { column.querySelector('.column-heading small').textContent = column.querySelectorAll('.task-card').length; });
  const count = $$('#hero-board .task-card').length;
  $('.demo-heading [data-i18n="tasks"]').textContent = language === 'ru' ? `${count} ${count % 10 === 1 && count % 100 !== 11 ? 'задача' : [2,3,4].includes(count % 10) && ![12,13,14].includes(count % 100) ? 'задачи' : 'задач'}` : `${count} tasks`;
}
function addDemoTask(title) {
  const card = document.createElement('article');
  card.className = 'task-card new-demo-task';
  const complete = document.createElement('button');
  complete.className = 'complete-circle';
  complete.type = 'button';
  complete.dataset.ariaI18n = 'completeTask';
  complete.setAttribute('aria-label', dictionary(language).completeTask);
  const content = document.createElement('div');
  const text = document.createElement('p');
  text.textContent = title;
  content.append(text);
  card.append(complete, content);
  $('#demo-inbox-tasks').append(card);
  $('#demo-inbox-tasks').scrollTop = $('#demo-inbox-tasks').scrollHeight;
  wireTask(card);
  updateCounts();
}
$$('.task-card').forEach(wireTask);
$('#hero-quick-add').addEventListener('submit', event => {
  event.preventDefault();
  const input = event.currentTarget.elements.task;
  const title = input.value.trim();
  if (!title) return;
  addDemoTask(title);
  input.value = '';
  $('#hero-demo-status').textContent = dictionary(language).trySaved;
});
$('#capture-form').addEventListener('submit', event => {
  event.preventDefault();
  const input = event.currentTarget.querySelector('textarea');
  const title = input.value.trim();
  if (!title) { input.focus(); return; }
  addDemoTask(title);
  input.value = '';
  $('#capture-success').textContent = dictionary(language).trySaved;
  animateContent($('#capture-success'));
});
$('#capture-form textarea').addEventListener('keydown', event => { if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) { event.preventDefault(); $('#capture-form').requestSubmit(); } });
$$('[data-language]').forEach(button => button.addEventListener('click', () => { translate(button.dataset.language, true); updateCounts(); }));
$$('[data-story]').forEach(button => button.addEventListener('click', () => setStory(button.dataset.story)));
$('.story-tabs').addEventListener('keydown', event => {
  const tabs = $$('.story-tabs button');
  const index = tabs.indexOf(document.activeElement);
  let next;
  if (event.key === 'ArrowRight') next = (index + 1) % tabs.length;
  if (event.key === 'ArrowLeft') next = (index + tabs.length - 1) % tabs.length;
  if (event.key === 'Home') next = 0;
  if (event.key === 'End') next = tabs.length - 1;
  if (next === undefined) return;
  event.preventDefault();
  setStory(tabs[next].dataset.story);
  tabs[next].focus();
});
$$('[data-view]').forEach(button => button.addEventListener('click', () => setView(button.dataset.view)));

const dialog = $('#download-dialog');
function updateDialog(platform) {
  $('#release-title').textContent = dictionary(language)[platform === 'mac' ? 'releaseTitleMac' : 'releaseTitleIos'];
  $('#release-text').textContent = dictionary(language)[platform === 'mac' ? 'releaseTextMac' : 'releaseTextIos'];
}
$$('[data-download]').forEach(button => button.addEventListener('click', () => {
  const platform = button.dataset.download;
  if (config.downloads[platform]) { window.location.assign(config.downloads[platform]); return; }
  dialogPlatform = platform;
  updateDialog(platform);
  dialog.classList.remove('dialog-closing');
  dialog.showModal();
}));
function closeDialog() {
  if (!dialog.open || dialog.classList.contains('dialog-closing')) return;
  dialog.classList.add('dialog-closing');
  setTimeout(() => { dialog.close(); dialog.classList.remove('dialog-closing'); dialogPlatform = null; }, reducedMotion.matches ? 0 : 130);
}
$$('[data-close-dialog]').forEach(button => button.addEventListener('click', closeDialog));
dialog.addEventListener('click', event => { const box = dialog.getBoundingClientRect(); if (event.clientX < box.left || event.clientX > box.right || event.clientY < box.top || event.clientY > box.bottom) closeDialog(); });
dialog.addEventListener('cancel', event => { event.preventDefault(); closeDialog(); });
dialog.addEventListener('keydown', event => { if (event.key === 'Enter') { event.preventDefault(); closeDialog(); } });

translate(language);
updateCounts();
if ('IntersectionObserver' in window && !reducedMotion.matches) {
  document.documentElement.classList.add('js');
  const observer = new IntersectionObserver(entries => { entries.forEach(entry => { if (!entry.isIntersecting) return; entry.target.classList.add('visible'); observer.unobserve(entry.target); }); }, { rootMargin: '0px 0px -35px 0px', threshold: .06 });
  $$('.reveal').forEach(element => observer.observe(element));
}
