// Google Analytics 4. Set CONFIG.GA_ID in config.js; empty = off.
// Visits from a browser that opened admin.html are not counted (localStorage 'ga-ignore').
(function () {
  var id = (typeof CONFIG !== 'undefined' && CONFIG.GA_ID) || '';
  if (!id) return;
  try { if (localStorage.getItem('ga-ignore') === '1') return; } catch (e) {}
  var s = document.createElement('script');
  s.async = true;
  s.src = 'https://www.googletagmanager.com/gtag/js?id=' + encodeURIComponent(id);
  document.head.appendChild(s);
  window.dataLayer = window.dataLayer || [];
  window.gtag = function () { dataLayer.push(arguments); };
  gtag('js', new Date());
  gtag('config', id);
})();
