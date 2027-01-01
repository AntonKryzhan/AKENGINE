// Installed into the pinned, self-contained Studio page by build_vegetation.py.
(() => {
    const host = window.chrome?.webview;
    if (!host) return;
    const ru = navigator.language.startsWith("ru");
    const bar = document.createElement("div");
    bar.id = "ak-tree-studio";
    bar.style.cssText = "position:fixed;bottom:89px;left:50%;transform:translateX(-50%);z-index:2147483640;" +
        "display:flex;flex-direction:row;width:max-content;align-items:center;gap:6px;padding:6px;border:1px solid #53677a;border-radius:9px;" +
        "color:#d5e0ec;background:#101b27f5;font:13px system-ui;box-shadow:0 6px 24px #0005";
    const note = document.createElement("span");
    note.style.cssText = "padding:0 8px;max-width:340px;white-space:normal;overflow-wrap:anywhere";
    note.textContent = "AK Engine";
    bar.append(note);
    function button(text, color, action) {
        const b = document.createElement("button");
        b.type = "button";
        b.textContent = text;
        b.style.cssText = "border:0;border-radius:5px;padding:8px 13px;color:white;white-space:nowrap;cursor:pointer;background:" + color;
        b.onclick = action;
        bar.append(b);
        return b;
    }
    let pending, target = "AK Engine";
    function exchange(text) {
        if (pending) throw Error("Busy");
        return new Promise((resolve, reject) => {
            pending = data => {
                pending = undefined;
                if (data === "invalid") reject(Error("Invalid TGE1 transfer"));
                else resolve(data);
            };
            host.postMessage(text);
        });
    }
    host.addEventListener("message", event => pending?.(event.data));
    const apply = button(ru ? "Сохранить в AK" : "Save to AK", "#147d64", async () => {
        if (pending || apply.disabled) return;
        apply.disabled = true;
        try {
            note.textContent = ru ? "Подготовка модели…" : "Building model…";
            const bytes = await window.akPack();
            if (!(bytes instanceof Uint8Array) || bytes.length > 268435456)
                throw Error(ru ? "Лимит модели 256 МиБ" : "256 MiB model limit");
            const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
            if (view.getUint32(4, true) > 16777216) throw Error("16 MiB recipe limit");
            await exchange("begin " + bytes.length);
            // Backpressure keeps at most one encoded chunk in the WebView message queue.
            for (let at = 0; at < bytes.length; at += 196608) {
                const end = Math.min(at + 196608, bytes.length);
                let binary = "";
                for (let i = at; i < end; i += 8192)
                    binary += String.fromCharCode(...bytes.subarray(i, Math.min(i + 8192, end)));
                note.textContent = Math.floor(end * 100 / bytes.length) + "%";
                await exchange("part " + btoa(binary));
            }
            const result = await exchange("end");
            if (result === "retry")
                note.textContent = target + (ru ? " · Не сохранено. Повторите или выберите другое имя" : " · Not saved. Retry or choose another name");
        } catch (error) {
            note.textContent = target + " · " + error.message;
        } finally {
            apply.disabled = false;
        }
    });
    button(ru ? "Закрыть" : "Close", "#354658", () => host.postMessage("close"));
    apply.disabled = true;
    const container = document.createElement("ak-engine");
    container.attachShadow({mode: "open"}).append(bar);
    window.addEventListener("load", async () => {
        document.body.append(container);
        try {
            const header = JSON.parse(await exchange("ready"));
            if (Object.keys(header).length) {
                note.title = header.akEditName || header.recipe?.species || target;
                const name = Array.from(note.title.split(/[\\/]/).pop());
                target = name.length > 34 ? "…" + name.slice(-33).join("") : name.join("");
                note.textContent = (ru ? "Открываем " : "Opening ") + target + "…";
                await window.akRestore(header);
                target += " · " + header.levels.length + " LOD";
            }
            if (typeof window.akPack !== "function") throw Error("Studio bridge unavailable");
            apply.disabled = false;
            note.textContent = target;
        } catch (error) {
            note.textContent = target + (ru ? " · Не удалось открыть. " : " · Open failed. ") + error.message;
        }
    }, { once: true });
})();
