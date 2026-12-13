(function () {
    const TABLE = "guestbook";
    let loadGeneration = 0;

    function config() {
        if (!window.SUPABASE_CONFIG) {
            throw new Error("database.js must be loaded before guestbook.js");
        }
        return window.SUPABASE_CONFIG;
    }

    function headers(extra) {
        const settings = config();
        return Object.assign({
            apikey: settings.publishableKey,
            Authorization: "Bearer " + settings.publishableKey
        }, extra || {});
    }

    function setStatus(message) {
        const status = document.getElementById("guestbook-status");
        if (status) status.textContent = message;
    }

    async function loadMessages(container) {
        const generation = ++loadGeneration;
        const settings = config();
        const url = new URL(settings.url + "/rest/v1/" + TABLE);
        url.searchParams.set("select", "*");
        url.searchParams.set("order", "created_at.desc");
        const response = await fetch(url.toString(), { headers: headers() });
        if (!response.ok) throw new Error("Could not load guestbook messages");

        const messages = await response.json();
        if (generation !== loadGeneration) return;
        container.replaceChildren();
        if (!messages.length) {
            container.textContent = "No messages yet.";
            return;
        }

        messages.forEach((entry) => {
            const article = document.createElement("article");
            const author = document.createElement("strong");
            const message = document.createElement("p");
            author.textContent = entry.name || entry.author || "Anonymous";
            message.textContent = entry.message || "";
            article.appendChild(author);
            if (entry.created_at) {
                const date = document.createElement("span");
                date.textContent = " • " + new Date(entry.created_at).toLocaleDateString();
                article.appendChild(date);
            }
            article.appendChild(message);
            if (entry.response) {
                const responseLine = document.createElement("p");
                responseLine.textContent = "Response: " + entry.response;
                article.appendChild(responseLine);
            }
            container.appendChild(article);
        });
    }

    async function submitMessage(form, container) {
        const settings = config();
        const formData = new FormData(form);
        const name = String(formData.get("name") || "").trim();
        const message = String(formData.get("message") || "").trim();
        if (!name || !message) {
            setStatus("Enter both a name and a message.");
            return false;
        }

        const response = await fetch(settings.url + "/rest/v1/" + TABLE, {
            method: "POST",
            headers: headers({
                "Content-Type": "application/json",
                Prefer: "return=minimal"
            }),
            body: JSON.stringify({ name: name, message: message })
        });
        if (response.status === 429) {
            setStatus("Guestbook limit reached. Please try again later.");
            return false;
        }
        if (!response.ok) throw new Error("Could not submit guestbook message");

        form.reset();
        await loadMessages(container);
        setStatus("Message submitted.");
        return true;
    }

    async function init() {
        const form = document.getElementById("guestbook-form");
        const container = document.getElementById("guestbook-messages");
        if (!form || !container) return;

        form.addEventListener("submit", async (event) => {
            event.preventDefault();
            const submitButton = form.querySelector("button[type='submit']");
            if (submitButton) submitButton.disabled = true;
            setStatus("");
            try {
                await submitMessage(form, container);
            } catch (error) {
                console.error(error);
                setStatus("Could not save your guestbook message.");
            } finally {
                if (submitButton) submitButton.disabled = false;
            }
        });

        try {
            await loadMessages(container);
        } catch (error) {
            console.error(error);
            container.textContent = "Guestbook messages are unavailable right now.";
        }
    }

    window.Guestbook = { init, loadMessages };
    if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", init);
    } else {
        init();
    }
})();