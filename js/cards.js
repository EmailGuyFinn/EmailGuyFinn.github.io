(function () {
    "function" === typeof window && (window.Cards = window.Cards || {});

    function config() {
        if (!window.SUPABASE_CONFIG) {
            throw new Error("database.js must be loaded before cards.js");
        }
        return window.SUPABASE_CONFIG;
    }

    async function fetchRows(table, query) {
        const settings = config();
        const url = new URL(settings.url + "/rest/v1/" + table);
        Object.entries(query || {}).forEach(([key, value]) => url.searchParams.set(key, value));

        const response = await fetch(url.toString(), {
            headers: {
                apikey: settings.publishableKey,
                Authorization: "Bearer " + settings.publishableKey
            }
        });
        if (!response.ok) {
            throw new Error("Could not load " + table + ": " + response.status);
        }
        return response.json();
    }

    function setText(root, id, value) {
        const element = root.querySelector('[data-field="' + id + '"]');
        if (element) element.textContent = value == null ? "" : value;
    }

    function setImage(root, id, url, alt) {
        const element = root.querySelector('[data-field="' + id + '"]');
        if (!element) return;
        element.src = url || "";
        element.alt = alt || "";
    }

    function replaceCards(listId, rows, render) {
        const list = document.getElementById(listId);
        if (!list) return;
        const template = list.querySelector("card-list-item");
        list.replaceChildren();

        rows.forEach((row) => {
            const card = template ? template.cloneNode(true) : document.createElement("card-list-item");
            render(card, row);
            list.appendChild(card);
        });
    }

    async function loadProjectCards() {
        const projects = await fetchRows("projects", {
            select: "*",
            order: "sort_order.asc"
        });
        const counts = document.querySelectorAll(".project-number");
        counts.forEach((element) => { element.textContent = String(projects.length); });

        const pinned = document.getElementById("pinned-projects");
        if (pinned) {
            replaceCards("pinned-projects",
                projects.filter((project) => project.is_pinned),
                (card, project) => {
                    setText(card, "emoji", project.emoji);
                    setText(card, "title", project.name);
                    setText(card, "description", project.short_description);
                    const button = card.querySelector('[data-action="view-page"]');
                    if (button) button.onclick = () => { window.location.href = "./pages/project.html?slug=" + encodeURIComponent(project.slug); };
                });
        }

        const all = document.getElementById("projects");
        if (all) {
            replaceCards("projects", projects, (card, project) => {
                card.dataset.status = project.status;
                card.dataset.filter = project.status;
                setText(card, "emoji", project.emoji);
                setText(card, "title", project.name);
                setText(card, "status", project.status);
                setText(card, "short-description", project.short_description);
                const button = card.querySelector('[data-action="view-page"]');
                if (button) button.onclick = () => { window.location.href = "./project.html?slug=" + encodeURIComponent(project.slug); };
            });
        }

        document.dispatchEvent(new CustomEvent("catalog:loaded"));
    }

    async function loadArtCards() {
        const art = await fetchRows("art_pieces", {
            select: "*",
            order: "sort_order.asc"
        });
        document.querySelectorAll(".art-number").forEach((element) => {
            element.textContent = String(art.length);
        });

        if (document.getElementById("pinned-art")) {
            replaceCards("pinned-art", art.filter((piece) => piece.is_pinned), (card, piece) => {
                setText(card, "title", piece.name);
                setImage(card, "image", piece.image_url, piece.image_alt_text);
                const button = card.querySelector('[data-action="see-art"]');
                if (button) button.onclick = () => { window.location.href = "./pages/art-peice.html?slug=" + encodeURIComponent(piece.slug); };
            });
        }

        if (document.getElementById("art")) {
            replaceCards("art", art, (card, piece) => {
                setText(card, "title", piece.name);
                setImage(card, "image", piece.image_url, piece.image_alt_text);
                const button = card.querySelector('[data-action="see-art"]');
                if (button) button.onclick = () => { window.location.href = "./art-peice.html?slug=" + encodeURIComponent(piece.slug); };
            });
        }
    }

    async function loadToolCards() {
        const tools = await fetchRows("tools", {
            select: "*",
            order: "sort_order.asc"
        });
        if (!document.getElementById("tools")) return;
        replaceCards("tools", tools, (card, tool) => {
            setImage(card, "icon", tool.icon_url, tool.name);
            setText(card, "name", tool.name);
            setText(card, "description", tool.description);
            const button = card.querySelector('[data-action="go-to"]');
            if (button) button.onclick = () => { window.open(tool.url, "_blank", "noopener,noreferrer"); };
        });
    }

    async function loadProjectDetail() {
        const slug = new URLSearchParams(window.location.search).get("slug");
        if (!slug || !document.querySelector('main[data-page="project"]')) return;
        const rows = await fetchRows("projects", {
            select: "*,project_references(*),project_images(*)",
            slug: "eq." + slug
        });
        const project = rows[0];
        if (!project) return;
        setText(document, "emoji", project.emoji);
        setText(document, "title", project.name);
        setText(document, "status", project.status);
        setText(document, "date", project.updated_at ? new Date(project.updated_at).toLocaleDateString() : "");
        setText(document, "short-description", project.short_description);
        setText(document, "description", project.description);
        const images = (project.project_images || []).sort((a, b) => a.sort_order - b.sort_order);
        const imageSection = document.getElementById("project-images-section");
        if (imageSection) imageSection.hidden = images.length === 0;
        replaceCards("project-images", images, (card, image) => {
            setImage(card, "image", image.image_url, image.alt_text);
        });

        const references = (project.project_references || []).sort((a, b) => a.sort_order - b.sort_order);
        const referenceSection = document.getElementById("project-links");
        const referenceList = document.getElementById("project-references");
        if (referenceSection) referenceSection.hidden = references.length === 0;
        if (referenceList) {
            referenceList.replaceChildren();
            references.forEach((reference) => {
                const item = document.createElement("li");
                const link = document.createElement("a");
                link.textContent = reference.label;
                link.href = reference.url;
                link.target = "_blank";
                link.rel = "noopener noreferrer";
                item.appendChild(link);
                referenceList.appendChild(item);
            });
        }
    }

    async function loadArtDetail() {
        const slug = new URLSearchParams(window.location.search).get("slug");
        if (!slug || !document.querySelector('main[data-page="art"]')) return;
        const rows = await fetchRows("art_pieces", {
            select: "*,connected_project:projects!art_pieces_connected_project_id_fkey(name,slug)",
            slug: "eq." + slug
        });
        const piece = rows[0];
        if (!piece) return;
        setText(document, "title", piece.name);
        setText(document, "description", piece.description);
        setText(document, "date", piece.created_at ? new Date(piece.created_at).toLocaleDateString() : "");
        setImage(document, "image", piece.image_url, piece.image_alt_text);

        const projectRow = document.getElementById("connected-project-row");
        const projectLink = document.getElementById("connected-project-link");
        if (piece.connected_project && projectRow && projectLink) {
            projectLink.textContent = piece.connected_project.name;
            projectLink.href = "./project.html?slug=" + encodeURIComponent(piece.connected_project.slug);
            projectRow.hidden = false;
        }
    }

    async function init() {
        try {
            const detailPage = document.querySelector("main");
            const detailLoader = detailPage && detailPage.dataset.page === "project"
                ? loadProjectDetail()
                : detailPage && detailPage.dataset.page === "art"
                    ? loadArtDetail()
                    : Promise.resolve();
            await Promise.all([loadProjectCards(), loadArtCards(), loadToolCards(), detailLoader]);
        } catch (error) {
            console.error(error);
        }
    }

    window.Cards = { init, fetchRows };
    if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", init);
    } else {
        init();
    }
})();
