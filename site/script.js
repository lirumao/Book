(function () {
  var downloadBtn = document.getElementById('download-btn');
  var versionEl = document.getElementById('release-version');

  // Progressive enhancement: show latest release tag and link directly to the APK asset.
  // Static fallback always points to https://github.com/lirumao/Book/releases/latest.
  if (downloadBtn && typeof window.fetch === 'function') {
    fetch('https://api.github.com/repos/lirumao/Book/releases/latest', {
      headers: { Accept: 'application/vnd.github+json' }
    })
      .then(function (res) {
        return res.ok ? res.json() : null;
      })
      .then(function (release) {
        if (!release) return;
        if (release.tag_name && versionEl) {
          versionEl.textContent = release.tag_name;
          versionEl.hidden = false;
        }
        var assets = Array.isArray(release.assets) ? release.assets : [];
        var apk = assets.find(function (item) {
          return typeof item.name === 'string' && item.name.endsWith('.apk');
        });
        if (apk && typeof apk.browser_download_url === 'string') {
          downloadBtn.href = apk.browser_download_url;
        } else if (typeof release.html_url === 'string') {
          downloadBtn.href = release.html_url;
        }
      })
      .catch(function () {
        // Keep static releases/latest URL on failure.
      });
  }

  // Lightweight accessible screenshot preview.
  var lightbox = document.getElementById('lightbox');
  var lightboxImg = document.getElementById('lightbox-img');
  var lightboxCaption = document.getElementById('lightbox-caption');
  var closeBtn = document.getElementById('lightbox-close');
  var triggers = document.querySelectorAll('.shot-trigger');

  if (!lightbox || typeof lightbox.showModal !== 'function' || !lightboxImg || !closeBtn) {
    return;
  }

  triggers.forEach(function (btn) {
    btn.addEventListener('click', function () {
      var full = btn.getAttribute('data-full');
      var caption = btn.getAttribute('data-caption') || '';
      if (!full) return;
      lightboxImg.src = full;
      lightboxImg.alt = caption;
      if (lightboxCaption) lightboxCaption.textContent = caption;
      lightbox.showModal();
    });
  });

  closeBtn.addEventListener('click', function () {
    lightbox.close();
  });

  lightbox.addEventListener('click', function (event) {
    if (event.target === lightbox) {
      lightbox.close();
    }
  });
})();
