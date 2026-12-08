(function () {
  var el = document.getElementById("play-map"), fmt = new Intl.NumberFormat("en-US");
  fetch("/assets/coverage.json").then(function (r) { return r.json(); }).then(function (data) {
    var names = {}, regions = {};
    data.regions.forEach(function (r) {
      names[r.id] = r.name; regions[r.id] = r;
      var n = document.querySelector('.region[data-region="' + r.id + '"] span');
      if (n) n.textContent = fmt.format(r.count) + " stops & gyms";
    });
    var tbody = document.getElementById("city-rows");
    data.cities.forEach(function (c) {
      var tr = tbody.insertRow();
      [c.name, names[c.region], fmt.format(c.count)].forEach(function (t) { tr.insertCell().textContent = t; });
    });
    document.getElementById("map-date").textContent = "Coverage updated " + data.generated + ".";
    if (!window.L) { el.textContent = "The map could not load. Check your connection and refresh."; return; }
    el.textContent = "";
    var map = L.map(el, { worldCopyJump: true, scrollWheelZoom: false }).setView([30, 20], 2);
    map.once("click", function () { map.scrollWheelZoom.enable(); });
    L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 19, referrerPolicy: "strict-origin-when-cross-origin",
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
    }).addTo(map);
    // Draw the squares per map tile: far faster than one layer object per square.
    var buckets = {};
    data.cells.forEach(function (c) { (buckets[Math.floor(c[0] / 5) + "," + Math.floor(c[1] / 5)] ||= []).push(c); });
    var Coverage = L.GridLayer.extend({
      createTile: function (coords) {
        var tile = document.createElement("canvas"), size = this.getTileSize();
        tile.width = size.x; tile.height = size.y;
        var g = tile.getContext("2d"), origin = coords.scaleBy(size), z = coords.z;
        var nw = map.unproject(origin, z), se = map.unproject(origin.add(size), z);
        g.fillStyle = "#025ae5";
        for (var y = Math.floor((se.lat - .1) / 5); y <= Math.floor((nw.lat + .1) / 5); y++)
          for (var x = Math.floor((nw.lng - .1) / 5); x <= Math.floor((se.lng + .1) / 5); x++)
            (buckets[y + "," + x] || []).forEach(function (c) {
              var a = map.project([c[0] + .05, c[1] - .05], z).subtract(origin), b = map.project([c[0] - .05, c[1] + .05], z).subtract(origin);
              if (b.x < 0 || b.y < 0 || a.x > size.x || a.y > size.y) return;
              g.globalAlpha = Math.min(.85, .25 + Math.log10(c[2] + 1) / 5);
              g.fillRect(a.x, a.y, Math.max(1, b.x - a.x), Math.max(1, b.y - a.y));
            });
        return tile;
      }
    });
    new Coverage({ zIndex: 2 }).addTo(map);
    document.querySelectorAll(".region").forEach(function (b) {
      b.onclick = function () {
        var r = regions[b.dataset.region];
        if (!r) return;
        map.flyTo([r.lat, r.lng], r.id === "vienna" ? 11 : r.id === "us" ? 4 : 5);
        el.scrollIntoView({ behavior: "smooth", block: "center" });
      };
    });
  }).catch(function () { el.textContent = "Coverage data could not load. Refresh to try again."; });
})();
