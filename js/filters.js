(function () {
    function normalizeStatus(status) {
        return status.toLowerCase().replace(/[^a-z0-9]+/g, "-");
    }

    function init(containerSelector) {
        const container = document.querySelector(containerSelector || "filter-buttons");
        const list = container ? container.parentElement.querySelector("card-list") : null;
        if (!container || !list) return;

        const buttons = Array.from(container.querySelectorAll(".filter-button, button"));
        let activeButton = null;
        let activeLabel = "All";

        function applyFilter(label) {
            const selected = label.toLowerCase() === "all";
            list.querySelectorAll("card-list-item").forEach((card) => {
                const status = card.dataset.status || card.dataset.filter || "";
                card.hidden = !selected && normalizeStatus(status) !== normalizeStatus(label);
            });
        }

        buttons.forEach((button) => {
            button.setAttribute("aria-pressed", "false");
            button.addEventListener("click", () => {
                const label = button.textContent.trim();
                activeButton = button;
                activeLabel = label;
                buttons.forEach((item) => item.setAttribute("aria-pressed", String(item === button)));
                applyFilter(label);
            });
        });

        const all = buttons.find((button) => button.textContent.trim().toLowerCase() === "all");
        if (all) all.click();

        document.addEventListener("catalog:loaded", () => {
            buttons.forEach((item) => item.setAttribute("aria-pressed", String(item === activeButton)));
            applyFilter(activeLabel);
        });
    }

    window.ProjectFilters = { init };
    if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", () => init());
    } else {
        init();
    }
})();
