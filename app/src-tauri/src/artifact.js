// Injetado só nas páginas do visualizador de artefatos (v1.15.0), no lugar do browser.js.
// Não há modo de design nem as ações do agente (window.__metis não existe aqui). Três tarefas:
// 1. Atalhos: ⌘K, ⌘R, ⌘1…⌘9 e ⌃] continuam valendo com o foco dentro do artefato. Fala com a
//    MÊTIS navegando para metis://key, que o app intercepta e cancela (browser.rs).
// 2. Só o artefato: a barra do claude.ai (título, ⋯, comentários, Compartilhar) fica invisível no
//    topo e o conteúdo sobe, porque a barra é da MÊTIS, no jeito do painel do Claude para Mac.
//    A barra continua no lugar, sem aparecer, para os menus do claude.ai abrirem logo abaixo dela.
//    No artefato de design, a segunda linha (páginas, Reproduzir, Compartilhar) é dele e fica.
//    O estilo vai por CSSOM (adoptedStyleSheets): o CSP do claude.ai bloqueia <style> injetado.
// 3. Botões: a barra da MÊTIS aperta os botões do claude.ai (__metisArtifact.acionar), e o menu
//    abre dentro da página. Conferido no claude.ai em 2026-12-08 (ver docs/ARTEFATOS.md).
(function () {
  if (window.top !== window || window.__metisArtifact) return;

  // --- atalhos -------------------------------------------------------------------------------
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

  // --- botões do claude.ai (pelo começo do aria-label, em português e em inglês) ------------
  var LABELS = {
    opcoes: ["Opções do artefato", "Artifact options"],
    compartilhar: ["Compartilhar", "Share"],
    // Ligado, o botão vira "Concluir comentários" (em inglês, provavelmente "Done commenting").
    comentar: ["Comentar", "Comment", "Concluir comentários", "Done comment", "Finish comment"],
    comentarios: ["Mais opções de comentário", "More comment options"],
  };

  function find(name, scope) {
    var prefixes = LABELS[name] || [];
    var buttons = (scope || document).querySelectorAll("button[aria-label]");
    for (var i = 0; i < buttons.length; i++) {
      var label = buttons[i].getAttribute("aria-label") || "";
      for (var j = 0; j < prefixes.length; j++) if (label.indexOf(prefixes[j]) === 0) return buttons[i];
    }
    return null;
  }

  function optionsButton() {
    var header = document.querySelector("header");
    return header ? find("opcoes", header) : null;
  }

  // O menu do claude.ai (Radix) abre no pointerdown; o painel de compartilhar, no click.
  function press(el) {
    var o = { bubbles: true, cancelable: true, button: 0, pointerType: "mouse", isPrimary: true, view: window };
    try {
      el.dispatchEvent(new PointerEvent("pointerdown", o));
    } catch (e) {}
    el.dispatchEvent(new MouseEvent("mousedown", o));
    try {
      el.dispatchEvent(new PointerEvent("pointerup", o));
    } catch (e) {}
    el.dispatchEvent(new MouseEvent("mouseup", o));
    el.dispatchEvent(new MouseEvent("click", o));
  }

  // --- só o artefato ---------------------------------------------------------------------------
  var only = true;
  var sheet = null;
  var marked = null;
  var MARK = "data-metis-linha";

  function clear() {
    if (sheet && document.adoptedStyleSheets) {
      document.adoptedStyleSheets = document.adoptedStyleSheets.filter(function (s) {
        return s !== sheet;
      });
    }
    sheet = null;
    if (marked) marked.removeAttribute(MARK);
    marked = null;
  }

  function apply() {
    if (!only) {
      if (sheet || marked) clear();
      return;
    }
    if (marked && marked.isConnected && sheet) return;
    if (!document.adoptedStyleSheets || typeof CSSStyleSheet === "undefined") return;
    var button = optionsButton();
    var main = document.querySelector("main");
    if (!button || !main) return;
    clear(); // mede sem o estilo de antes
    var header = button.closest("header");
    var box = header.getBoundingClientRect();
    if (box.height <= 0) return;
    // A primeira linha: o maior pedaço do header que contém o ⋯, ocupa a largura e é mais baixo que
    // ele. Com botão do header fora dela, há uma segunda linha (artefato de design) e só a primeira
    // some; sem, o header inteiro some.
    var row = null;
    for (var n = button.parentElement; n && n !== header; n = n.parentElement) {
      var r = n.getBoundingClientRect();
      if (r.height > 0 && r.width >= box.width * 0.9 && r.height < box.height - 2) row = n;
    }
    var rest = 0;
    if (row) {
      var all = header.querySelectorAll("button");
      for (var i = 0; i < all.length; i++) if (!row.contains(all[i]) && all[i].getBoundingClientRect().height > 0) rest++;
    }
    var target = rest ? row : header;
    var height = Math.round(target.getBoundingClientRect().height);
    var top = parseFloat(getComputedStyle(main).top) || 0;
    target.setAttribute(MARK, "");
    marked = target;
    sheet = new CSSStyleSheet();
    sheet.replaceSync(
      "[" + MARK + "]{position:absolute!important;top:0!important;left:0!important;right:0!important;opacity:0!important;pointer-events:none!important}" +
        "main{top:" + Math.max(0, top - height) + "px!important}"
    );
    document.adoptedStyleSheets = document.adoptedStyleSheets.concat([sheet]);
  }

  // O claude.ai monta a página depois de carregar e a refaz ao trocar de versão: confere a cada
  // mudança (com folga) e a cada segundo. Sem requestAnimationFrame: a página escondida não o roda.
  var pending = false;
  function soon() {
    if (pending) return;
    pending = true;
    setTimeout(function () {
      pending = false;
      try {
        apply();
      } catch (e) {}
    }, 60);
  }
  new MutationObserver(soon).observe(document, { childList: true, subtree: true });
  setInterval(soon, 1000);
  window.addEventListener("resize", function () {
    if (marked) clear();
    soon();
  });

  window.__metisArtifact = {
    /** Liga ou desliga o modo só o artefato (desligado, a página fica como no claude.ai). */
    so: function (value) {
      only = !!value;
      try {
        apply();
      } catch (e) {}
      return only;
    },
    /** Aperta um botão do claude.ai: opcoes, compartilhar, comentar ou comentarios. Com outro
     *  menu do claude.ai aberto, fecha ele antes (o mesmo botão de novo fecha o próprio menu). */
    acionar: function (name) {
      var header = document.querySelector("header");
      var button = name === "opcoes" ? optionsButton() : (header && find(name, header)) || find(name);
      if (!button) return false;
      var open = header ? header.querySelectorAll('button[aria-expanded="true"]') : [];
      var other = false;
      for (var i = 0; i < open.length; i++) if (open[i] !== button) other = true;
      if (other) {
        document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", code: "Escape", bubbles: true }));
        setTimeout(function () {
          press(button);
        }, 80);
      } else press(button);
      return true;
    },
    /** O que a barra da MÊTIS espelha: com quem está compartilhado, se o modo de comentar está
     *  ligado e o título (o aviso de título trocado se perde quando a interface recarrega). */
    estado: function () {
      var header = document.querySelector("header");
      var share = header ? find("compartilhar", header) : null;
      var comment = header ? find("comentar", header) || header.querySelector('button[aria-pressed="true"][aria-label]') : null;
      return {
        share: share ? share.getAttribute("aria-label") || "" : "",
        commenting: comment ? comment.getAttribute("aria-pressed") === "true" : null,
        title: String(document.title || ""),
        only: only,
      };
    },
  };
})();
