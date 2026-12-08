// Injetado só nas páginas do visualizador de artefatos (v1.15.0), no lugar do browser.js.
// Não há modo de design nem as ações do agente (window.__metis não existe aqui): o artefato
// não tem como pedir nada à MÊTIS. A única mensagem é a de atalho, para ⌘K, ⌘R, ⌘1…⌘9 e
// ⌃] continuarem valendo com o foco dentro do artefato. Fala navegando para metis://key,
// que o app intercepta e cancela (browser.rs).
(function () {
  if (window.top !== window || window.__metisArtifact) return;
  window.__metisArtifact = true;
  var FORWARD = { k: 1, p: 1, d: 1, r: 1, ",": 1, "=": 1, "-": 1, "0": 1, "1": 1, "2": 1, "3": 1, "4": 1, "5": 1, "6": 1, "7": 1, "8": 1, "9": 1 };
  window.addEventListener(
    "keydown",
    function (e) {
      var key = (e.key || "").toLowerCase();
      var meta = e.metaKey && !e.ctrlKey && !e.altKey;
      var forward =
        (meta && !e.shiftKey && FORWARD[key]) ||
        (meta && e.shiftKey && (e.code === "KeyB" || e.code === "KeyM")) ||
        (e.ctrlKey && !e.metaKey && (e.code === "Backquote" || e.code === "BracketRight"));
      if (!forward) return;
      e.preventDefault();
      e.stopPropagation();
      try {
        var data = { key: e.key, code: e.code, meta: e.metaKey, shift: e.shiftKey, ctrl: e.ctrlKey, alt: e.altKey };
        window.location.href = "metis://key?d=" + encodeURIComponent(JSON.stringify(data));
      } catch (err) {}
    },
    true
  );
})();
