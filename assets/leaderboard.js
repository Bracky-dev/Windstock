/* Project Windstock — leaderboard page */
(function () {
  var body = document.getElementById("lb-body");
  var tabs = Array.prototype.slice.call(document.querySelectorAll(".lb-tab"));
  var periods = Array.prototype.slice.call(document.querySelectorAll(".lb-period"));
  var resetNote = document.getElementById("lb-reset");
  var levelCol = document.querySelector('th[data-col="level"]');
  var TEAMS = ["No team", "Mystic", "Valor", "Instinct"];
  var current = "caught";
  var period = "week";          // "week" | "all"; the weekly board has no level
  var me = "";

  function el(tag, cls, text) {
    var node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function ago(ms) {
    var s = Math.max(0, (Date.now() - ms) / 1000);
    if (s < 90) return "just now";
    if (s < 3600) return Math.round(s / 60) + " min ago";
    if (s < 86400) return Math.round(s / 3600) + " h ago";
    return Math.round(s / 86400) + " d ago";
  }

  function message(text) {
    body.textContent = "";
    var tr = el("tr");
    var td = el("td", "lb-empty", text);
    td.colSpan = 7;
    tr.appendChild(td);
    body.appendChild(tr);
  }

  function render(rows) {
    if (!rows.length) {
      message(period === "week" ? "Nobody's scored this week yet. Go catch something!" : "Nobody's on the board yet. Be the first!");
      return;
    }
    body.textContent = "";
    rows.forEach(function (r) {
      var tr = el("tr", r.key === me ? "lb-me" : "");
      tr.appendChild(el("td", "lb-rank" + (r.rank <= 3 ? " top" : ""), String(r.rank)));
      var who = el("td");
      var dot = el("span", "lb-team t" + r.team);
      dot.title = TEAMS[r.team] || "";
      who.appendChild(dot);
      who.appendChild(el("span", "lb-name", r.username));
      if (r.spoofer) {
        var tag = el("span", "lb-spoof", "W GPS");
        tag.title = "Plays with the Windstock GPS spoofer";
        who.appendChild(tag);
      }
      if (r.trainer && r.trainer.toLowerCase() !== r.username.toLowerCase()) who.appendChild(el("span", "lb-sub", "in game: " + r.trainer));
      tr.appendChild(who);
      ["level", "caught", "spun", "walked"].forEach(function (k) {
        var text = k === "walked" ? km(r.walked) : Number(r[k]).toLocaleString();
        var td = el("td", "num" + (k === current ? " sorted" : ""), text);
        if (k === "level" && period === "week") td.hidden = true;
        tr.appendChild(td);
      });
      tr.appendChild(el("td", "num lb-hide-sm", ago(r.updatedAt)));
      body.appendChild(tr);
    });
  }

  function km(n) {
    n = Number(n) || 0;
    return (n < 100 ? n.toFixed(1) : Math.round(n).toLocaleString()) + " km";
  }

  function resetsIn(ms) {
    var h = Math.max(0, Math.round((ms - Date.now()) / 3600000));
    return h >= 48 ? "Resets in " + Math.round(h / 24) + " days" : "Resets in " + Math.max(1, h) + " h";
  }

  function load(by) {
    if (period === "week" && by === "level") by = "caught";
    current = by;
    var want = period + "/" + by;
    tabs.forEach(function (t) {
      t.hidden = period === "week" && t.dataset.by === "level";
      t.setAttribute("aria-selected", String(t.dataset.by === by));
    });
    periods.forEach(function (p) { p.setAttribute("aria-selected", String(p.dataset.period === period)); });
    if (levelCol) levelCol.hidden = period === "week";
    fetch("/api/leaderboard?period=" + period + "&by=" + encodeURIComponent(by), { cache: "no-store" })
      .then(function (r) { return r.json(); })
      .then(function (data) {
        if (period + "/" + current !== want) return;
        resetNote.textContent = period === "week" && data.weekEndsAt ? resetsIn(data.weekEndsAt) : "";
        render(data.rows || []);
      })
      .catch(function () { message("Couldn't load the leaderboard. Try again in a moment."); });
  }

  tabs.forEach(function (t) { t.addEventListener("click", function () { load(t.dataset.by); }); });
  periods.forEach(function (p) { p.addEventListener("click", function () { period = p.dataset.period; load(current); }); });

  fetch("/api/account/me", { cache: "no-store" })
    .then(function (r) { return r.ok ? r.json() : null; })
    .then(function (data) { if (data && data.profile) me = data.profile.key; })
    .catch(function () {})
    .then(function () { load(current); });

  setInterval(function () { if (!document.hidden) { load(current); } }, 15000);
})();
