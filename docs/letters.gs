// GomezTools: страница, которая пересылает автору письма от тулса. Живёт в Google Apps Script на его аккаунте.
// Шлёт только хозяину страницы, адреса почты здесь нет нарочно. Что приходит, описано в PRIVACY.md.
//
// Как поставить: https://script.google.com/create, вставить этот текст, «Начать развертывание», «Новое развертывание»,
// тип «Веб-приложение», «Запуск от имени»: «От моего имени», «У кого есть доступ»: «Все». Адрес, который кончается на
// /exec, вписать в GomezTools/core/letters.lua, строка DOOR.

const KINDS = { start: 'новый человек', error: 'ошибка', fell: 'игра закрылась сама', broken: 'тулс не загрузился', survey: 'анкета', test: 'проба' };
const A_DAY = 60;      // писем в день всего: у Google предел 100
const FROM_ONE = 8;    // от одного человека
const SAME = 3;        // одинаковых ошибок от разных людей, дальше и так понятно
const LONGEST = 8000;

function doPost(e) {
  try {
    const raw = e && e.postData && e.postData.contents || '';
    if (raw.length > 40000) return say('no');
    const m = JSON.parse(raw);
    if (!m || !Object.prototype.hasOwnProperty.call(KINDS, m.kind) || !/^\d+(\.\d+){1,3}$/.test(m.version) || !/^[0-9a-f]{16}$/.test(m.id)
      || !/^([0-9a-f]{12})?$/.test(m.sign) || typeof m.text !== 'string') return say('no');
    const lock = LockService.getScriptLock();
    if (!lock.tryLock(15000)) return say('later');
    try { return say(take(m)); } finally { lock.releaseLock(); }
  } catch (error) {
    console.error(error);
    return say('no');
  }
}

function doGet() { return say('GomezTools'); }
function say(text) { return ContentService.createTextOutput(text); }

function take(m) {
  const store = PropertiesService.getScriptProperties();
  const today = Utilities.formatDate(new Date(), 'Europe/Kiev', 'yyyy-MM-dd');
  let day = JSON.parse(store.getProperty('day') || '{}');
  if (day.date !== today) day = { date: today, all: 0, from: {}, same: {} };
  if (m.kind === 'start' && store.getProperty('id ' + m.id)) return 'ok';
  const sign = m.sign && m.version + ' ' + m.sign;
  if (day.all >= A_DAY || (day.from[m.id] || 0) >= FROM_ONE || sign && (day.same[sign] || 0) >= SAME) return 'ok, enough';

  // Анкету шлют только те, кто разрешил. Ник и сервер в ней первыми строками, ставим их в тему письма
  const who = m.kind === 'survey' && m.text.match(/^Ник: ([\w\[\].]{1,30})\r?\nСервер: ([^\r\n]{1,40})/);
  let people = Number(store.getProperty('people') || 0);
  if (m.kind === 'start') people++;
  MailApp.sendEmail({
    to: Session.getEffectiveUser().getEmail(),
    subject: 'GomezTools ' + m.version + ': ' + KINDS[m.kind] + (m.kind === 'start' ? ', всего ' + people : '') + (who ? ', ' + who[1] + ', ' + who[2] : ''),
    body: m.text.slice(0, LONGEST) + '\n\nУстановка ' + m.id + (m.sign ? ', ошибка ' + m.sign : ''),
    name: 'GomezTools'
  });
  if (m.kind === 'start') store.setProperties({ people: String(people), ['id ' + m.id]: today });
  day.all++;
  day.from[m.id] = (day.from[m.id] || 0) + 1;
  if (sign) day.same[sign] = (day.same[sign] || 0) + 1;
  store.setProperty('day', JSON.stringify(day));
  return 'ok';
}
