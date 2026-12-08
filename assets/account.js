/* Project Windstock — profile page */
(function () {
  var $ = function (id) { return document.getElementById(id); };
  var TEAMS = ["No team", "Mystic", "Valor", "Instinct"];

  function el(tag, cls, text) {
    var node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function api(method, url, payload) {
    var opts = { method: method, cache: "no-store", headers: {} };
    if (payload) {
      opts.headers["Content-Type"] = "application/json";
      opts.body = JSON.stringify(payload);
    }
    return fetch(url, opts).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (data) { data.status = r.status; return data; });
    });
  }

  function when(ms) {
    try { return new Date(ms).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" }); } catch (e) { return ""; }
  }

  function showSignedOut() {
    $("acct-title").innerHTML = "Sign <em>in.</em>";
    $("signed-out").hidden = false;
    $("signed-in").hidden = true;
    $("acct-out-wrap").hidden = true;
  }

  function showProfile(p) {
    $("acct-title").textContent = "";
    $("acct-title").appendChild(document.createTextNode("Hi, "));
    $("acct-title").appendChild(el("em", "", p.username + "."));
    $("acct-lede").textContent = (p.gameName ? (p.email ? "Signed in as " + p.email + ". " : "") + "In the game, sign in with " + p.gameName + " and your password. " : "Your profile is shared by the website and the app. ") + "Profile created " + when(p.createdAt) + ".";
    $("gamename-card").hidden = !p.gameName;
    $("gamename-now").textContent = p.gameName
      ? "Sign in to the game with " + p.gameName + " and your password. You can change it here."
      : "The game's login box can't type an email, so pick a username to sign in with (letters and numbers).";
    if (p.gameName && document.activeElement !== $("gamename-form").gameName) $("gamename-form").gameName.value = p.gameName;
    $("signed-out").hidden = true;
    $("signed-in").hidden = false;
    $("acct-out-wrap").hidden = false;

    var stats = $("acct-stats");
    stats.textContent = "";
    if (p.stats) {
      [["Caught", p.stats.caught], ["Spun", p.stats.spun], ["Level", p.stats.level]].forEach(function (s) {
        var box = el("div", "acct-stat");
        box.appendChild(el("b", "", Number(s[1]).toLocaleString()));
        box.appendChild(el("span", "", s[0]));
        stats.appendChild(box);
      });
      $("acct-stats-note").textContent = (p.stats.trainer ? p.stats.trainer + " · " : "") + (TEAMS[p.stats.team] || "") + " · last report " + when(p.stats.updatedAt);
    } else {
      $("acct-stats-note").textContent = p.email ? "No stats yet. Sign in to the game with your game username and password and go catch something." : "No stats yet. Sign in from the app and turn on “Report my stats”.";
    }

    $("acct-show").checked = p.showOnLeaderboard;

  }

  (function () {
    var form = $("gamename-form");
    form.addEventListener("submit", function (event) {
      event.preventDefault();
      var error = form.querySelector(".acct-error");
      var button = form.querySelector("button[type=submit]");
      var name = form.gameName.value.trim();
      error.textContent = "";
      if (!/^[A-Za-z0-9]{3,16}$/.test(name)) { error.textContent = "Game usernames are 3-16 letters and numbers (no spaces, dots or @)."; return; }
      button.disabled = true;
      api("POST", "/api/account/gamename", { gameName: name })
        .then(function (d) { if (d.ok && d.profile) { showProfile(d.profile); error.textContent = "Saved."; } else error.textContent = d.error || "Something went wrong."; })
        .catch(function () { error.textContent = "Couldn't reach the server."; })
        .then(function () { button.disabled = false; });
    });
  })();

  var flash = new URLSearchParams(location.search).get("discord");
  if (flash === "failed") $("discord-error").textContent = "Discord sign-in didn't finish. Try again.";

  $("password-form").addEventListener("submit", function (event) {
    event.preventDefault();
    var f = event.target;
    var error = f.querySelector(".acct-error");
    error.textContent = "";
    if (f.newPassword.value.length < 8) { error.textContent = "Passwords need at least 8 characters."; return; }
    api("POST", "/api/account/password", { newPassword: f.newPassword.value })
      .then(function (d) { if (d.ok) { f.reset(); error.textContent = "Password changed."; } else error.textContent = d.error || "Something went wrong."; })
      .catch(function () { error.textContent = "Couldn't reach the server."; });
  });

  $("danger-form").addEventListener("submit", function (event) {
    event.preventDefault();
    var f = event.target;
    var what = event.submitter && event.submitter.value === "delete" ? "delete" : "reset";
    var error = f.querySelector(".acct-error");
    error.textContent = "";
    if (!f.password.value) { error.textContent = "Type your password first."; return; }
    var sure = what === "delete"
      ? "Delete your account? Your profile, trainer, Pokémon and leaderboard place are gone for good."
      : "Reset your progress? Your trainer starts over at level 1 with no Pokémon. Your login stays.";
    if (!window.confirm(sure)) return;
    if (what === "delete" && window.prompt("Type DELETE to delete your account.") !== "DELETE") return;
    api("POST", "/api/account/" + what, { password: f.password.value })
      .then(function (d) {
        if (!d.ok) { error.textContent = d.error || "Something went wrong."; return; }
        f.reset();
        if (what === "delete") { showSignedOut(); $("acct-lede").textContent = "Your account was deleted. Thanks for playing."; return; }
        showProfile(d.profile);
        error.textContent = "Done. Your trainer starts over next time you sign in to the game (within a minute).";
      })
      .catch(function () { error.textContent = "Couldn't reach the server."; });
  });

  $("acct-show").addEventListener("change", function (e) {
    api("POST", "/api/account/settings", { showOnLeaderboard: e.target.checked }).then(function (d) { if (d.profile) showProfile(d.profile); });
  });
  $("acct-clear").addEventListener("click", function () {
    if (!window.confirm("Clear your stats? The app will send them again next time it reports.")) return;
    api("POST", "/api/account/settings", { clearStats: true }).then(function (d) { if (d.profile) showProfile(d.profile); });
  });
  $("acct-logout").addEventListener("click", function () {
    api("POST", "/api/account/logout", {}).then(showSignedOut);
  });

  api("GET", "/api/account/me").then(function (d) {
    if (d.ok && d.profile) showProfile(d.profile); else showSignedOut();
  }).catch(showSignedOut);
})();
