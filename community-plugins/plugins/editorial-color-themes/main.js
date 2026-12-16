// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

var EDITORIAL_SWATCHES = [
    {
        id: "coastal-aqua",
        code: "SWATCH #7CC8CE",
        name: "Coastal Aqua",
        hex: "#7CC8CE",
        darkWindow: "#121E21",
        darkView: "#0E171A",
        darkHeader: "#0A1214",
        lightWindow: "#F3FAFA",
        lightView: "#FFFFFF",
        lightHeader: "#E2F2F4"
    },
    {
        id: "deep-navy",
        code: "SWATCH #0F4C81",
        name: "Deep Navy",
        hex: "#0F4C81",
        darkWindow: "#101824",
        darkView: "#0B121B",
        darkHeader: "#080D14",
        lightWindow: "#F4F7FB",
        lightView: "#FFFFFF",
        lightHeader: "#E3ECF5"
    },
    {
        id: "crimson-berry",
        code: "SWATCH #BB2649",
        name: "Crimson Berry",
        hex: "#BB2649",
        darkWindow: "#1F1317",
        darkView: "#180E12",
        darkHeader: "#120A0D",
        lightWindow: "#FBF5F7",
        lightView: "#FFFFFF",
        lightHeader: "#F4E4E8"
    },
    {
        id: "periwinkle",
        code: "SWATCH #6667AB",
        name: "Periwinkle",
        hex: "#6667AB",
        darkWindow: "#181824",
        darkView: "#12121C",
        darkHeader: "#0E0E16",
        lightWindow: "#F6F6FB",
        lightView: "#FFFFFF",
        lightHeader: "#E8E8F4"
    },
    {
        id: "terracotta-coral",
        code: "SWATCH #FF6F61",
        name: "Terracotta Coral",
        hex: "#FF6F61",
        darkWindow: "#211615",
        darkView: "#19100F",
        darkHeader: "#120B0A",
        lightWindow: "#FCF6F5",
        lightView: "#FFFFFF",
        lightHeader: "#F7E7E5"
    },
    {
        id: "warm-mocha",
        code: "SWATCH #A47764",
        name: "Warm Mocha",
        hex: "#A47764",
        darkWindow: "#1E1917",
        darkView: "#171311",
        darkHeader: "#110E0C",
        lightWindow: "#FAF7F5",
        lightView: "#FFFFFF",
        lightHeader: "#EFE8E4"
    },
    {
        id: "soft-apricot",
        code: "SWATCH #FFBE98",
        name: "Soft Apricot",
        hex: "#FFBE98",
        darkWindow: "#201916",
        darkView: "#181210",
        darkHeader: "#120D0B",
        lightWindow: "#FCF8F5",
        lightView: "#FFFFFF",
        lightHeader: "#F7EDE6"
    },
    {
        id: "emerald-teal",
        code: "SWATCH #009B77",
        name: "Emerald Teal",
        hex: "#009B77",
        darkWindow: "#111D1A",
        darkView: "#0C1613",
        darkHeader: "#08100E",
        lightWindow: "#F3FAF8",
        lightView: "#FFFFFF",
        lightHeader: "#E1F1EC"
    },
    {
        id: "sage-moss",
        code: "SWATCH #88B04B",
        name: "Sage Moss",
        hex: "#88B04B",
        darkWindow: "#171D13",
        darkView: "#11160E",
        darkHeader: "#0C100A",
        lightWindow: "#F7FAF3",
        lightView: "#FFFFFF",
        lightHeader: "#E9F1DF"
    },
    {
        id: "royal-violet",
        code: "SWATCH #5F4B8B",
        name: "Royal Violet",
        hex: "#5F4B8B",
        darkWindow: "#191622",
        darkView: "#13101A",
        darkHeader: "#0E0C13",
        lightWindow: "#F7F5FA",
        lightView: "#FFFFFF",
        lightHeader: "#EAE5F2"
    }
];

function buildPickerHtml() {
    var swatchesJson = JSON.stringify(EDITORIAL_SWATCHES);
    var cards = EDITORIAL_SWATCHES.map(function (s) {
        return "<div class='card'>"
            + "<div class='swatch' style='background:" + s.hex + "'></div>"
            + "<div class='meta'>"
            + "<div class='code'>" + s.code + "</div>"
            + "<div class='name'>" + s.name + "</div>"
            + "<div class='hex'>" + s.hex + "</div>"
            + "<div class='actions'>"
            + "<button onclick=\"applySwatch('" + s.id + "', false)\">Light</button>"
            + "<button onclick=\"applySwatch('" + s.id + "', true)\">Dark</button>"
            + "</div></div></div>";
    }).join("");

    return "<!DOCTYPE html><html><head><meta charset='utf-8'><style>"
        + "body{font-family:system-ui,-apple-system,sans-serif;margin:0;padding:20px;background:#16181d;color:#eef1f6;}"
        + "h2{margin:0 0 6px 0;font-size:18px;} p{margin:0 0 16px 0;color:#9aa3b2;font-size:13px;}"
        + ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:12px;}"
        + ".card{background:#21242c;border:1px solid #303540;border-radius:10px;overflow:hidden;}"
        + ".swatch{height:76px;}"
        + ".meta{padding:10px 12px;}"
        + ".code{font-size:10px;letter-spacing:0.06em;color:#9aa3b2;font-weight:700;}"
        + ".name{font-size:14px;font-weight:700;margin:2px 0;}"
        + ".hex{font-family:monospace;font-size:11px;color:#9aa3b2;margin-bottom:8px;}"
        + ".actions{display:flex;gap:6px;}"
        + "button{flex:1;padding:5px 8px;border:1px solid #3e4554;background:#2b303b;color:#eef1f6;border-radius:6px;cursor:pointer;font-size:12px;font-weight:600;}"
        + "button:hover{background:#3a4150;}"
        + "</style></head><body>"
        + "<h2>Editorial Color Swatch Studio</h2>"
        + "<p>Select any color swatch in Light or Dark mode to theme the Imladris workbench.</p>"
        + "<div class='grid'>" + cards + "</div>"
        + "<script>var SWATCHES=" + swatchesJson + ";"
        + "function applySwatch(id, dark){"
        + "var sw=SWATCHES.find(function(x){return x.id===id;}); if(!sw)return;"
        + "if(window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.imladrisHost){"
        + "window.webkit.messageHandlers.imladrisHost.postMessage({"
        + "action:'apply_theme',name:sw.name,accent:sw.hex,isDark:!!dark,"
        + "windowBg:dark?sw.darkWindow:sw.lightWindow,"
        + "viewBg:dark?sw.darkView:sw.lightView,"
        + "headerBg:dark?sw.darkHeader:sw.lightHeader,"
        + "fg:dark?'#f2f4f8':'#1e232a'});"
        + "}}</script>"
        + "</body></html>";
}

function onload() {
    imladris.ui.addRibbonButton({
        id: "editorial-color-themes",
        label: "Color Studio",
        icon: "preferences-desktop-theme-symbolic",
        onClick: function () {
            imladris.ui.openWebDialog({
                title: "Editorial Color Swatch Studio",
                html: buildPickerHtml(),
                width: 680,
                height: 520
            });
        }
    });
}

function onunload() {
}
