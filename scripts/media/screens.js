// Экраны КиноЗала: разметка повторяет приложение, фильмы и люди выдуманы. Поменялся экран в приложении — правится здесь.

const icon = require('./icons');
const films = require('./scenes');

const row = (html, cls = '', style = '') => `<div class="row ${cls}" style="${style}">${html}</div>`;
const capsule = (text, cls = '') => `<span class="capsule ${cls}">${text}</span>`;
const chips = (items) => `<div class="chips">${items.map((t) => capsule(t)).join('')}</div>`;

// MARK: Общие части

const MENU = [
  ['search', 'Поиск'], ['home', 'Главная'], ['bell', 'Новые серии'], ['calendar', 'Скоро выйдет'],
  'Каталог', ['film', 'Фильмы'], ['tv', 'Сериалы'], ['sparkles', 'Мультфильмы'], ['wand', 'Аниме'], ['masks', 'Передачи и шоу'], ['stack', 'Подборки'],
  'Библиотека', ['play', 'Смотрю', 5], ['saved', 'Буду смотреть', 12], ['pause', 'Перестал смотреть', 3], ['check', 'Просмотрен', 48], ['bookmark', 'Закладки'],
  'На этом Mac', ['clock', 'История'], ['download', 'Загрузки'],
];
const logo = (media) => row(`<img src="${media}/icon.png"><div>Кино<span class="zal">Зал</span></div>`, 'logo');

function sidebar(media, chosen, signedIn = true) {
  const items = (signedIn ? MENU : MENU.slice(0, 2)).map((item) => typeof item === 'string'
    ? `<h6>${item}</h6>`
    : row(`${icon(item[0])}<span>${item[1]}</span>${item[2] ? `<em>${item[2]}</em>` : ''}`, `item ${item[1] === chosen ? 'on' : ''}`)).join('');
  const account = signedIn
    ? `<div class="avatar"><svg viewBox="0 0 28 28" fill="#eeedeb"><circle cx="14" cy="11" r="4.6"/><path d="M5 24q9-13 18 0z"/></svg></div><div>Зритель<small>Premium · 30 дн.</small></div>`
    : capsule(`${icon('person', 15)}Войти`, 'big signin');
  return `<div class="side"><div class="lights"><i></i><i></i><i></i></div><div class="round bar" style="left:176px">${icon('sidebar', 19)}</div>
    ${logo(media)}<div class="menu">${items}</div>${row(account, 'account')}</div>`;
}

const app = (media, chosen, page, { height = 796, back = false, signedIn = true, over = '' } = {}) =>
  `<div class="app" style="height:${height}px"><div class="page">${page}</div>${sidebar(media, chosen, signedIn)}
    ${back ? `<div class="round bar" style="left:228px;background:#fafafa">${icon('back', 18)}</div>` : ''}${over}</div>`;

/** Карточка: [сцена, подпись, что на постере]. */
function card([key, subtitle, { note, kind, rate, progress } = {}]) {
  return `<div class="card"><div class="poster">${films.poster(key)}
      ${rate ? `<span class="badge rate">${rate}</span>` : ''}${kind ? `<span class="badge kind">${kind}</span>` : ''}
      ${progress ? `<div class="bar-progress"><i style="width:${progress * 100}%"></i></div>` : ''}${note ? `<span class="badge note">${note}</span>` : ''}</div>
    <div class="caption"><b>${films.name(key)}</b><p>${subtitle}</p></div></div>`;
}
const grid = (cards, top) => `<div class="grid" style="margin-top:${top}px">${cards.map(card).join('')}</div>`;

// MARK: Фильмы на экранах

const WATCHING = [
  ['train', 'Осталось 21 мин · Сегодня', { kind: 'Ещё 3 серии', note: '2 сезон 5 серия · Дубляж', progress: 0.55 }],
  ['whale', 'Осталось 1 ч 8 мин · Вчера', { note: 'Дубляж · 6+', progress: 0.3 }],
  ['rain', '2024–… · 25.12.2026', { kind: 'След. 4 сезон', note: '3 сезон 12 серия' }],
  ['fox', '2025–… · 12.12.2026', { kind: 'Ещё 2 серии', note: '1 сезон 7 серия' }],
  ['north', '2026–… · 19.11.2026', { kind: 'Ещё 8 серий', note: '1 сезон 1 серия' }],
];
const series = (note) => ({ note });

// MARK: Экраны

const screens = {
  home: (media) => app(media, 'Главная', `
    <div class="hero"><div class="scene">${films.scene('lighthouse')}</div>
      <div class="text"><div class="kicker">Сейчас в тренде</div><h1 style="font-size:32px;line-height:40px;margin-top:12px">${films.name('lighthouse')}</h1>
        <div style="color:var(--fg55);font-size:14px;font-weight:500;margin-top:4px">${films.original('lighthouse')}</div>
        ${row('<span class="tag">IMDb <b>7.9</b></span><span class="tag">КП <b>8.1</b></span><span>2026 &nbsp;·&nbsp; Исландия &nbsp;·&nbsp; Драмы, Приключения &nbsp;·&nbsp; 1 ч 52 мин &nbsp;·&nbsp; 12+</span>', 'meta')}
        <div class="body">Смотритель старого маяка замечает в море огни, которых нет ни на одной карте. Чтобы узнать, кто их зажигает, ему впервые за двадцать лет придётся покинуть остров.</div>
        ${row(capsule('<svg width="11" height="12" viewBox="0 0 11 12" fill="#fff"><path d="M0 0 11 6 0 12z"/></svg>Смотреть', 'big main') + capsule(`${icon('info', 15)}Подробнее`, 'big'), '', 'gap:12px;margin-top:16px')}</div>
      <div class="row dots"><i class="on"></i><i></i><i></i><i></i><i></i></div></div>
    <div style="position:absolute;left:48px;right:48px;top:713px"><h2 class="row" style="gap:7px">Продолжить просмотр ${icon('next', 15, 2.6)}</h2>
      <div class="line" style="margin-top:8px">${WATCHING.map(card).join('')}</div></div>`),

  catalog: (media) => app(media, 'Фильмы', `
    ${row(`<h1>Фильмы</h1>${capsule(`${icon('filter', 14)}Последние поступления`)}`, 'head', 'align-items:center')}
    <div style="margin:20px 0 14px">${chips(['Арт-хаус', 'Биографические', 'Боевики', 'Вестерны', 'Военные', 'Детективы', 'Детские', 'Документальные', 'Драмы', 'Зарубежные', 'Исторические', 'Комедии', 'Концерт', 'Короткометражные', 'Криминал', 'Мелодрамы', 'Музыкальные', 'Мюзиклы', 'Познавательные', 'Приключения', 'Путешествия', 'Семейные', 'Спортивные', 'Театр', 'Триллеры', 'Ужасы', 'Фантастика', 'Фэнтези'])}</div>
    ${row(`<span style="color:var(--accent)">${icon('trophy')}</span><b style="font-size:14px;font-weight:600">Найти лучшие фильмы</b><span class="select" style="width:172px">любого жанра ${icon('updown', 13)}</span><span class="select" style="width:130px">за все время ${icon('updown', 13)}</span>${capsule('Показать')}`, '', 'display:inline-flex;gap:10px;height:46px;padding:0 14px;border-radius:12px;background:var(--surface)')}
    ${grid([['lighthouse', '2026, Исландия, Драмы'], ['whale', '2026, Норвегия, Семейные'], ['desert', '2025, Марокко, Приключения'], ['volcano', '2026, Чили, Триллеры'], ['theatre', '2024, Франция, Детективы'], ['road', '2026, Мексика, Боевики'],
      ['cabin', '2025, Финляндия, Драмы'], ['planet', '2026, Канада, Фантастика'], ['sail', '2023, Греция, Мелодрамы'], ['robot', '2026, Япония, Фантастика'], ['castle', '2025, Чехия, Фэнтези'], ['balloons', '2024, Новая Зеландия, Приключения']], 22)}`),

  collections: (media) => app(media, 'Подборки', `<h1>Подборки</h1><div style="display:grid;grid-template-columns:repeat(4,264px);gap:38px 21px;margin:20px 0 0 3px">
    ${[['sail', 'Фильмы про море', 64], ['planet', 'Фильмы про космос', 118], ['cabin', 'Зимние фильмы', 47], ['castle', 'Сказки и замки', 73], ['road', 'Фильмы про дорогу', 52], ['theatre', 'Фильмы о театре', 29], ['cat', 'Фильмы про кошек', 36], ['mushrooms', 'Мультфильмы про лес', 41], ['volcano', 'Фильмы-катастрофы', 85], ['balloons', 'Фильмы про путешествия', 96], ['robot', 'Мультфильмы про роботов', 58], ['rain', 'Городские детективы', 77]]
      .map(([key, name, count]) => `<div><div class="poster" style="aspect-ratio:264/158">${films.wide(key)}<span class="badge kind">${count}</span></div><div class="caption" style="height:33px"><b>${name}</b></div></div>`).join('')}</div>`),

  search: (media) => app(media, 'Поиск', `
    ${row(`${icon('search', 19, 2.3)}<span style="border-left:2px solid var(--accent);padding-left:1px;line-height:22px">Фильмы, сериалы, мультфильмы...</span>`, '', 'width:680px;height:42px;gap:10px;padding:0 16px;border-radius:12px;border:1px solid #777;background:#f4f4f4;font-size:18px;font-weight:500;color:var(--fg55)')}
    ${row('<h2>Недавние запросы</h2><span style="font-weight:600;color:var(--fg55)">Очистить</span>', 'head', 'margin:21px 0 9px')}
    ${chips(['Ночной поезд', 'Робот и цветок', 'фильмы про море', 'Лисий лес', 'Кольцо Орланды', 'Грибная пора'])}
    <h2 style="margin-top:27px">Популярно сейчас</h2>
    ${grid([['planet', '2026, Канада, Фантастика'], ['train', '2025 - ..., Польша, Детективы', series('Сезон 2 Серия 5')], ['lighthouse', '2026, Исландия, Драмы'], ['rain', '2024 - ..., Корея, Детективы', series('Сезон 3 Серия 12')], ['castle', '2025, Чехия, Фэнтези'], ['robot', '2026, Япония, Фантастика'],
      ['fox', '2025 - ..., Канада, Приключения', series('Сезон 1 Серия 9')], ['road', '2026, Мексика, Боевики'], ['mushrooms', '2026, Эстония, Семейные'], ['north', '2026 - ..., Норвегия, Драмы', series('Сезон 1 Серия 8')], ['desert', '2025, Марокко, Приключения'], ['cat', '2024, Турция, Комедии']], 8)}`),

  title: (media) => app(media, '', `<div style="display:flex;gap:36px"><div class="poster" style="width:320px;height:480px;border-radius:14px;flex:none">${films.poster('train')}</div>
    <div style="flex:1;min-width:0"><div class="kicker">Сериал · 16+</div><h1 style="font-size:40px;line-height:48px;margin-top:6px">${films.name('train')}</h1>
      <div style="color:var(--fg55);font-size:14px;font-weight:500;margin-top:5px">${films.original('train')}</div>
      ${row(capsule('<svg width="11" height="12" viewBox="0 0 11 12" fill="#fff"><path d="M0 0 11 6 0 12z"/></svg>2 сезон, 5 серия · 26:40', 'big main') + `<span class="round" style="width:32px;height:32px">${icon('restart', 16)}</span>` + capsule(`${icon('wave', 15)}Дубляж ${icon('down', 13, 2.6)}`, 'big') + ['film', 'bookmark', 'check', 'download'].map((n) => `<span class="round" style="width:32px;height:32px">${icon(n, 16)}</span>`).join(''), '', 'gap:8px;margin:18px 0')}
      <div class="body" style="margin-bottom:18px">В экспрессе, который идёт без остановок, каждую ночь становится на одного пассажира больше. Проводница Вера знает всех, кто садился на первой станции, и решает выяснить, откуда берутся остальные. Во втором сезоне поезд сворачивает на ветку, которой нет в расписании, а навстречу ему выходит точно такой же состав.</div>
      ${[['Рейтинг сайта', `<div class="row" style="gap:3px">${Array.from({ length: 10 }, (_, i) => `<svg width="17" height="17" viewBox="0 0 24 24" fill="${i < 8 ? '#2b2b2b' : '#d5d5d5'}"><path d="m12 1.8 3.1 6.7 7.3.8-5.4 5 1.5 7.2L12 17.9l-6.5 3.6L7 14.3l-5.4-5 7.3-.8z"/></svg>`).join('')}<b style="margin-left:7px">8.2</b><span style="color:var(--fg38);margin-left:6px">(314)</span></div>`],
        ['Оценки', chips(['IMDb&nbsp; <em>7.4</em>', 'КиноПоиск&nbsp; <em style="opacity:1;color:#3b9a3f">7.6</em>'])], ['Режиссёр', chips(['Анна Полесская'])], ['Дата выхода', '14 ноября 2025 года'], ['Длительность', '48 мин'], ['Слоган', '<i>«Следующей станции нет»</i>'], ['Страна', chips(['Польша'])],
        ['Жанр', chips(['Детективы', 'Триллеры', 'Мистические'])], ['В списках', chips(['Лучшие детективы 2025 года · 4 место', 'Лучшие триллеры 2025 года · 11 место'])], ['Подборки', chips(['Фильмы про поезда'])]]
        .map(([name, value]) => `<div class="fact"><span>${name}</span>${value}</div>`).join('')}</div></div>`, { back: true }),

  person: (media) => app(media, '', `<div style="display:flex;gap:28px;align-items:flex-end;margin-top:56px"><div class="poster" style="width:172px;height:258px;border-radius:12px;overflow:visible;box-shadow:0 10px 34px rgba(0,0,0,.3)">${PORTRAIT}</div>
    <div><h1 style="font-size:32px;line-height:38px">Лев Заозёрный</h1><div style="color:var(--fg55);font-size:15px;font-weight:500;margin:5px 0 12px">Lev Zaozerny</div>
      ${[['Карьера', 'актер, продюсер'], ['Дата рождения', '9 мая, 1984 (42 года)'], ['Место рождения', 'Светлый Берег'], ['Рост', '1.81 м']].map(([a, b]) => `<div class="fact" style="margin-bottom:2px"><span style="width:136px">${a}</span>${b}</div>`).join('')}
      <div style="margin-top:9px">${capsule(`${icon('share', 15)}Поделиться`)}</div></div></div>
    <h2 style="margin:27px 0 8px">Актёр <span style="font-size:13px;font-weight:500;color:var(--fg55);margin-left:5px">14</span></h2>
    <div class="line">${[['lighthouse', '2026, Исландия, Драмы', { rate: '8.1' }], ['train', '2025 - ..., Польша, Детективы', { rate: '7.6' }], ['theatre', '2024, Франция, Детективы', { rate: '7.5' }], ['sail', '2023, Греция, Мелодрамы', { rate: '7.4' }], ['desert', '2025, Марокко, Приключения', { rate: '7.3' }], ['rain', '2024 - ..., Корея, Детективы', { rate: '7.2' }], ['volcano', '2026, Чили, Триллеры', { rate: '7.1' }], ['cabin', '2025, Финляндия, Драмы', { rate: '7.0' }]].map(card).join('')}</div>
    <h2 style="margin:30px 0 8px">Продюсер <span style="font-size:13px;font-weight:500;color:var(--fg55);margin-left:5px">2</span></h2><div class="line">${[['sail', '', { rate: '7.4' }], ['cabin', '', { rate: '7.0' }]].map(card).join('')}</div>`, { back: true }),

  bookmarks: (media) => app(media, 'Закладки', `
    ${row(`<div><h1>Закладки</h1><div class="sub">Посмотреть · 12</div></div>${row(capsule(`${icon('plus', 13, 2.4)}Новая папка`) + capsule(`${icon('filter', 14)}По дате добавления`), '', 'gap:10px')}`, 'head')}
    ${row(capsule('Посмотреть <em>12</em>', 'on') + capsule('С детьми <em>6</em>') + capsule('Пересмотреть <em>4</em>'), '', 'gap:8px;margin-top:18px')}
    ${grid([['robot', '2026, Япония, Фантастика'], ['castle', '2025, Чехия, Фэнтези'], ['north', '2026 - ..., Норвегия, Драмы', series('Сезон 1 Серия 8')], ['balloons', '2024, Новая Зеландия, Приключения'], ['cat', '2024, Турция, Комедии'], ['planet', '2026, Канада, Фантастика'],
      ['road', '2026, Мексика, Боевики'], ['mushrooms', '2026, Эстония, Семейные'], ['fox', '2025 - ..., Канада, Приключения', series('Сезон 1 Серия 9')], ['theatre', '2024, Франция, Детективы'], ['desert', '2025, Марокко, Приключения'], ['volcano', '2026, Чили, Триллеры']], 18)}`),

  library: (media) => app(media, 'Смотрю', `<h1>Смотрю</h1><div class="sub">5 тайтлов</div>
    ${row(capsule('Все <em>5</em>', 'on') + capsule('Сериалы <em>4</em>') + capsule('Фильмы <em>1</em>'), '', 'gap:8px;margin-top:16px')}${grid(WATCHING, 22)}`),

  upcoming: (media) => {
    const item = (key, text, close) => row(`<div class="poster">${films.poster(key)}</div><div style="flex:1"><b>${films.name(key)}</b><p>${text}</p></div>${close ? `<span class="round" style="width:30px;height:30px">${icon('close', 15, 2.2)}</span>` : ''}`, 'card-row');
    const day = (name) => `<h2 style="margin:19px 0 8px">${name}</h2>`;
    return app(media, 'Скоро выйдет', `<h1>Скоро выйдет</h1><div class="sub">Серии того, что вы смотрите, и ожидаемые премьеры</div>
      ${day('Завтра')}${item('train', '2 сезон, 6 серия · «Встречный»')}${item('rain', '4 сезон, 1 серия · «Ливень»')}
      ${day('Вторник, 5 января · через 4 дня')}${item('fox', '1 сезон, 10 серия · «След»')}
      ${day('Напоминания')}${item('mushrooms', 'Вышел 24 декабря, на сайте ещё нет', true)}${item('planet', 'Среда, 3 марта · через 61 день', true)}`);
  },

  settings: (media) => {
    const sections = [['gear', 'Основное', '#8e8e93'], ['video', 'Плеер', '#ef4b43'], ['download', 'Загрузки', '#2f7df6'], ['seal', 'MyShows', '#3db85c'], ['devices', 'Устройства', '#35b6c9'], ['refresh', 'Обновления', '#b544d6'], ['drive', 'Данные', '#5b52e0'], ['info', 'О программе', '#8e8e93']];
    const setting = (name, note, control) => `<div class="setting"><div><b>${name}</b>${note ? `<p>${note}</p>` : ''}</div>${control}</div>`;
    const toggle = (on) => `<span class="toggle ${on ? 'on' : ''}"></span>`;
    const select = (text, width) => `<span class="select" style="width:${width}px;flex:none">${text} ${icon('updown', 13)}</span>`;
    return `<div class="app" style="width:900px;height:594px"><div style="position:absolute;inset:0 auto 0 0;width:217px;border-right:1px solid #e8e8e8"><div class="lights" style="left:9px;top:9px"><i></i><i></i><i></i></div>
      ${row(`<img src="${media}/icon.png" width="30" height="30"><div><b style="font-size:15px;font-weight:600">Настройки</b><div style="font-size:12px;color:var(--fg55)">КиноЗал</div></div>`, '', 'gap:10px;margin:52px 0 17px 20px')}
      ${sections.map(([name, title, color]) => row(`<span class="tile" style="background:${color}">${icon(name, 14, 2.2)}</span>${title}`, '', `gap:10px;height:34px;margin:0 12px 2px;padding-left:6px;border-radius:8px;font-size:13.5px;font-weight:${title === 'Плеер' ? '600;background:#dcdcdc' : 500}`)).join('')}</div>
      <div style="position:absolute;left:217px;right:0;top:44px;padding:0 32px 0 36px"><h1>Плеер</h1><div class="sub" style="font-size:13.5px">Как открывается, выглядит и звучит видео</div>
        <div style="font-weight:600;font-size:12.5px;color:var(--fg55);margin-top:22px">Воспроизведение</div><div class="group">${setting('Качество по умолчанию', 'С ним начинается видео; поменять можно в самом плеере', select('1080p', 186))}${setting('Открывать плеер на весь экран', '', toggle(false))}${setting('Автопереход на следующую серию', 'В последнюю минуту — отсчёт, потом следующая серия. Выключите, чтобы плеер останавливался в конце', toggle(true))}${setting('Прятать главное окно, пока открыт плеер', 'Оно вернётся, когда плеер закроется', toggle(true))}</div>
        <div style="font-weight:600;font-size:12.5px;color:var(--fg55)">Картинка и звук</div><div class="group">${setting('Картинка', 'Как видео ложится в окно', '<span class="segments"><span class="on">Вместить</span><span>Заполнить</span><span>Растянуть</span></span>')}${setting('Подсветка вокруг видео', 'Поля вокруг кадра мягко светятся его цветами. Работает в режиме «Вместить»', toggle(true))}${setting('Пространственное аудио', 'Объёмный звук в наушниках, которые его поддерживают', select('Выключено', 252))}</div></div></div>`;
  },

  welcome: (media) => onboarding(media, 0, `<div style="flex:1"></div><img src="${media}/icon.png" width="76" height="76"><div style="font-size:15px;font-weight:500;color:var(--fg55);margin-top:14px">Добро пожаловать в</div>
    <div style="font-size:32px;font-weight:700;letter-spacing:-.04em;margin-top:2px">Кино<span class="zal">Зал</span></div><div style="font-size:14px;font-weight:500;color:var(--fg80);margin-top:10px">Каталог, плеер, закладки и загрузки в одном окне на Mac.</div>
    <div class="field" style="width:100%;padding:18px;margin-top:24px;text-align:left"><b style="font-weight:600">Прежде чем начать</b>
      ${['Программа <b>ничего не размещает и не распространяет</b>: она лишь показывает страницы сайта, которые вы открываете, а загрузки сохраняет только на вашем Mac.', 'Программа <b>не связана</b> с сайтом и правообладателями.', 'Адрес сайта <b>указываете вы сами</b>.', 'Соблюдайте <b>законы своей страны</b>.', 'Программа предоставляется <b>«как есть»</b>, без каких-либо гарантий.']
        .map((t, i) => `<div style="display:flex;gap:10px;line-height:18px;margin-top:${i ? 7 : 11}px;color:var(--fg80)"><b style="color:var(--accent)">•</b><span>${t}</span></div>`).join('')}</div>
    <div style="flex:1.6"></div>${capsule('Принимаю', 'main wide')}<div style="font-size:12.5px;font-weight:500;color:var(--fg38);margin-top:12px">Не сейчас — выйти</div>`),

  address: (media) => onboarding(media, 1, `<div style="flex:1"></div><span class="round" style="width:54px;height:54px;background:rgba(255,85,0,.14);color:var(--accent)">${icon('globe', 26)}</span><h1 style="margin-top:16px">Адрес сайта</h1>
    <div style="font-size:14px;font-weight:500;line-height:19px;color:var(--fg55);margin-top:8px">В приложении нет адреса сайта: его указываете вы. Скопируйте адрес из адресной строки браузера.</div>
    ${row(`${row(`${icon('globe', 17)}https://адрес-сайта`, 'field', 'flex:1;height:44px;padding:0 13px;gap:10px;font-size:15px;color:var(--fg38)')}${capsule('Проверить', 'off')}`, '', 'width:100%;gap:10px;margin-top:28px')}
    ${row(`${icon('info', 14)}Вставьте адрес из браузера и нажмите «Проверить».`, '', 'align-self:flex-start;gap:6px;margin-top:10px;font-size:12.5px;font-weight:500;color:var(--fg55)')}
    <div style="flex:1"></div><div style="font-size:12px;font-weight:500;color:var(--fg38);margin-bottom:14px">Адрес можно сменить в любой момент: Настройки → Основное.</div>${capsule('Назад', 'wide')}`),

  banner: (media) => `<div style="position:relative;width:1440px;height:500px;overflow:hidden;background:radial-gradient(900px 620px at 40% 30%, #fbdfc2, transparent), linear-gradient(90deg, #fffaf5, #f3f2f0)">
    <div style="position:absolute;left:80px;top:100px"><img src="${media}/icon.png" width="110" height="110" style="display:block"><div style="font-size:84px;line-height:96px;font-weight:700;letter-spacing:-.045em;margin-top:22px">Кино<span class="zal">Зал</span></div>
      <div style="font-size:23px;line-height:33px;font-weight:500;color:var(--fg55);margin-top:12px">Фильмы, сериалы, мультфильмы и аниме<br>в настоящем приложении для Mac</div></div>
    <div style="position:absolute;left:660px;top:60px;border-radius:18px;transform:scale(.667);transform-origin:0 0;overflow:hidden;box-shadow:0 20px 80px rgba(0,0,0,.25)">${screens.home(media)}</div></div>`,
};

const onboarding = (media, step, content) => app(media, 'Главная', '', { signedIn: false, over: `<div class="dim"></div><div class="sheet"><div class="steps">${[0, 1, 2].map((i) => `<i class="${i === step ? 'on' : i < step ? 'past' : ''}"></i>`).join('')}</div>${content}</div>` });

const PORTRAIT = `<svg viewBox="0 0 172 258" style="border-radius:12px"><defs><linearGradient id="wall" x2="0" y2="1"><stop stop-color="#f3c98b"/><stop offset="1" stop-color="#d9795a"/></linearGradient></defs>
  <rect width="172" height="258" fill="url(#wall)"/><path d="M8 258q4-66 78-66t78 66z" fill="#23435c"/><path d="M62 190 86 222l24-32-10-10H72z" fill="#f4efe6"/><path d="M70 150h32v44q-16 16-32 0z" fill="#d99f78"/>
  <ellipse cx="86" cy="116" rx="41" ry="52" fill="#ecb78e"/><path d="M45 124q0 48 41 52 41-4 41-52-6 20-20 22-21-8-42 0-14-2-20-22z" fill="#4a2e22"/><path d="M42 116q-8-66 48-66 48 2 40 66-4-26-16-36-34 8-56-4-12 14-16 40z" fill="#3a231a"/>
  <path d="M60 105q8-6 17-1M95 104q9-5 17 1" stroke="#3a231a" stroke-width="4" fill="none" stroke-linecap="round"/><circle cx="69" cy="115" r="3.6" fill="#2a1a14"/><circle cx="103" cy="115" r="3.6" fill="#2a1a14"/>
  <path d="M86 116l-5 20h9" stroke="#c98861" stroke-width="3" fill="none" stroke-linecap="round" stroke-linejoin="round"/><path d="M75 152q11 7 22 0" stroke="#f0b9a0" stroke-width="3.5" fill="none" stroke-linecap="round"/></svg>`;

module.exports = screens;
