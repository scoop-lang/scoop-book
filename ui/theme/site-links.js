// 在右上角按钮区末尾加一个指向 Scoop 官网的图标链接，图标是 Scoop 的 logo
// （src/images/logo.svg）。mdBook 只支持一个 git-repository-url 链接（GitHub 图标，
// 在 book.toml 里配置），其他链接没有配置项，所以在这里补上。
(function () {
    var buttons = document.querySelector("#mdbook-menu-bar .right-buttons");
    if (!buttons) {
        return;
    }
    var img = document.createElement("img");
    img.src = path_to_root + "images/logo.svg";
    img.alt = "";
    img.className = "scoop-site-logo";

    // 套一层 fa-svg，沿用 mdBook 给其他图标设置的间距和行高
    var icon = document.createElement("span");
    icon.className = "fa-svg";
    icon.appendChild(img);

    var link = document.createElement("a");
    link.href = "https://scoop-lang.org/";
    link.title = "Scoop 官网";
    link.setAttribute("aria-label", "Scoop 官网");
    link.appendChild(icon);
    buttons.appendChild(link);
})();
