// Keep language links shareable. The default Turkish page retains old anchors.
(() => {
  function selectLanguage() {
    const hash = location.hash.slice(1);
    const lang = /^(en|ar)(-|$)/.exec(hash)?.[1] || 'tr';
    const root = document.documentElement;
    root.lang = lang;
    root.dir = lang === 'ar' ? 'rtl' : 'ltr';
    root.classList.add('localized');
    document.title = document.querySelector('title').dataset[lang];
  }
  selectLanguage();
  window.addEventListener('hashchange', () => {
    const previous = document.documentElement.lang;
    selectLanguage();
    if (previous !== document.documentElement.lang) {
      const target = document.getElementById(location.hash.slice(1));
      if (target) target.scrollIntoView();
    }
  });
})();
