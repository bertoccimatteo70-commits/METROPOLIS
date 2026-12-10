(function () {
  "use strict";

  var frame = document.getElementById("gameFrame");
  var game = document.getElementById("game");
  var fullscreenBtn = document.getElementById("fullscreenBtn");
  var loading = document.getElementById("gameLoading");

  if (game && loading) {
    var hideLoading = function () {
      loading.classList.add("is-hidden");
    };
    game.addEventListener("load", hideLoading);
    // The iframe can finish before this script runs, so check its state too.
    try {
      if (game.contentDocument && game.contentDocument.readyState === "complete") {
        hideLoading();
      }
    } catch (error) {
      /* Cross-origin iframe: the load event above still applies. */
    }
  }

  function isFullscreen() {
    return document.fullscreenElement === frame;
  }

  if (fullscreenBtn && frame) {
    if (!document.fullscreenEnabled) {
      fullscreenBtn.disabled = true;
      fullscreenBtn.textContent = "Full screen unavailable";
    }

    fullscreenBtn.addEventListener("click", function () {
      if (document.fullscreenElement) {
        document.exitFullscreen();
        return;
      }
      var request = frame.requestFullscreen || frame.webkitRequestFullscreen;
      if (!request) {
        return;
      }
      var result = request.call(frame);
      if (result && typeof result.catch === "function") {
        result.catch(function () {});
      }
    });

    document.addEventListener("fullscreenchange", function () {
      fullscreenBtn.textContent = isFullscreen() ? "Exit full screen" : "Full screen";
    });
  }

  document.querySelectorAll("[data-launch]").forEach(function (link) {
    link.addEventListener("click", function () {
      if (!game) {
        return;
      }
      window.setTimeout(function () {
        game.focus();
      }, 500);
    });
  });

  var year = document.getElementById("year");
  if (year) {
    year.textContent = String(new Date().getFullYear());
  }
})();
