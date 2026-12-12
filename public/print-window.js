/*
 * Comportamento das janelas de impressão (hemocomponentes, ficha de sepse, documentos de solicitação).
 * Fica num arquivo do próprio site, e não embutido no HTML, porque a política de segurança do
 * passomed.com.br (script-src 'self') bloqueia scripts embutidos — as janelas são blobs criados
 * pela página e herdam essa política. Botões: data-print="one|all" e data-action="print|close".
 */
(function () {
  function ready(fn) { if (document.readyState !== "loading") fn(); else document.addEventListener("DOMContentLoaded", fn); }
  ready(function () {
    var docs = Array.prototype.slice.call(document.querySelectorAll(".doc"));
    var tabs = Array.prototype.slice.call(document.querySelectorAll(".tab"));
    function current() {
      var k = location.hash.replace(/^#\/?/, "");
      return docs.some(function (d) { return d.dataset.key === k; }) ? k : docs[0] && docs[0].dataset.key;
    }
    function show() {
      if (!docs.length) return;
      var k = current();
      docs.forEach(function (d) { d.classList.toggle("active", d.dataset.key === k); });
      tabs.forEach(function (t) {
        var on = t.dataset.key === k;
        t.classList.toggle("active", on);
        t.setAttribute("aria-selected", on ? "true" : "false");
        if (on && t.scrollIntoView) t.scrollIntoView({ block: "nearest", inline: "nearest" });
      });
      window.scrollTo(0, 0);
    }
    window.addEventListener("hashchange", show);
    window.addEventListener("afterprint", function () { document.body.dataset.print = "one"; });
    document.addEventListener("click", function (e) {
      var el = e.target && e.target.closest ? e.target.closest("button[data-print],button[data-action]") : null;
      if (!el) return;
      var mode = el.getAttribute("data-print");
      var action = el.getAttribute("data-action");
      if (mode) { document.body.dataset.print = mode; window.print(); }
      else if (action === "print") window.print();
      else if (action === "close") window.close();
    });
    show();
  });
})();
