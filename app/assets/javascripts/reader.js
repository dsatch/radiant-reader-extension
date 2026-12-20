// The reader's script for the public site, linked by r:reader_js. The old
// public/javascripts/reader.js needed jQuery, which Radiant no longer
// brings; this does the same three things without it, when the page loads:
//
// - div.notice and div.error get an "x" link that fades them out;
// - a.toggle shows or hides the element its rel attribute selects,
//   swapping "more" and "fewer" in its text;
// - a.remotecontent is replaced by the HTML at its address, asked for as
//   the old script's Ajax did (Accept: text/javascript, as an XHR).
//
// The old file also carried jQuery colour animations and $.fn.blush,
// which nothing in the reader used; they aren't kept.
(function () {
  function closers() {
    document.querySelectorAll("div.notice, div.error").forEach(function (flash) {
      var closer = document.createElement("a");
      closer.href = "#";
      closer.className = "closer";
      closer.textContent = "x";
      closer.addEventListener("click", function (event) {
        event.preventDefault();
        flash.style.transition = "opacity 0.2s";
        flash.style.opacity = "0";
        setTimeout(function () { flash.style.display = "none"; }, 200);
      });
      flash.appendChild(closer);
    });
  }

  function togglers() {
    document.querySelectorAll("a.toggle").forEach(function (link) {
      link.addEventListener("click", function (event) {
        event.preventDefault();
        var target = document.querySelector(link.getAttribute("rel"));
        if (!target) return;
        var hidden = getComputedStyle(target).display === "none";
        target.style.display = hidden ? "" : "none";
        if (hidden && getComputedStyle(target).display === "none") target.style.display = "block";
        link.textContent = hidden ? link.textContent.replace("more", "fewer") : link.textContent.replace("fewer", "more");
      });
    });
  }

  function remoteContent() {
    document.querySelectorAll("a.remotecontent").forEach(function (link) {
      var url = link.getAttribute("href");
      if (!url) return;
      link.classList.add("waiting");
      fetch(url, { headers: { "Accept": "text/javascript", "X-Requested-With": "XMLHttpRequest" }, credentials: "same-origin" })
        .then(function (response) { return response.text(); })
        .then(function (html) { link.outerHTML = html; });
    });
  }

  function start() { closers(); togglers(); remoteContent(); }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start);
  else start();
})();
