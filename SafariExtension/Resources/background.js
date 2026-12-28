const APP = "br.dev.fabiosantos.acervo";

function readPage() {
  const html = document.documentElement.outerHTML;
  return { url: location.href, title: document.title, selection: String(getSelection() || ""), html: html.length < 3000000 ? html : "" };
}

async function pageOf(tab) {
  const plain = { url: tab?.url, title: tab?.title };
  try {
    const [r] = await browser.scripting.executeScript({ target: { tabId: tab.id }, func: readPage });
    return r?.result?.url ? r.result : plain;
  } catch {
    return plain;
  }
}

const isWeb = (url) => /^https?:/i.test(url || "");
const send = (message) => browser.runtime.sendNativeMessage(APP, message);

async function save(page) {
  if (!isWeb(page.url)) return { ok: false, why: "address" };
  const id = crypto.randomUUID();
  try {
    const r = await send({ action: "save", id, ...page });
    if (r?.ok) return r;
  } catch {}
  // The address alone is enough: the app fetches the rest by itself.
  try {
    return (await send({ action: "save", id, url: page.url, title: page.title })) || { ok: false, why: "app" };
  } catch {
    return { ok: false, why: "app" };
  }
}

const currentTab = async () => (await browser.tabs.query({ active: true, currentWindow: true }))[0] || (await browser.tabs.query({ active: true, lastFocusedWindow: true }))[0];

async function mark(tabId, ok) {
  await browser.action.setBadgeBackgroundColor({ color: "#1D6A4B" });
  await browser.action.setBadgeText({ tabId, text: ok ? "✓" : "!" });
  setTimeout(() => browser.action.setBadgeText({ tabId, text: "" }), 2200);
}

browser.runtime.onInstalled.addListener(() => {
  browser.contextMenus.create({ id: "link", title: browser.i18n.getMessage("save_link"), contexts: ["link"] });
  browser.contextMenus.create({ id: "image", title: browser.i18n.getMessage("save_image"), contexts: ["image"] });
  browser.contextMenus.create({ id: "page", title: browser.i18n.getMessage("save_page"), contexts: ["page", "selection"] });
});

browser.contextMenus.onClicked.addListener(async (info, tab) => {
  const page = info.menuItemId === "link" ? { url: info.linkUrl } : info.menuItemId === "image" ? { url: info.srcUrl } : await pageOf(tab);
  mark(tab.id, (await save(page)).ok);
});

browser.commands.onCommand.addListener(async () => {
  const tab = await currentTab();
  if (tab) mark(tab.id, (await save(await pageOf(tab))).ok);
});

async function answer(m) {
  if (m.action === "open") {
    // The popup knows its own window, the background sometimes does not.
    const tab = m.tab || (await currentTab());
    const page = await pageOf(tab);
    const saved = await save(page);
    const shelves = saved.ok ? (await send({ action: "shelves" }).catch(() => ({}))).shelves : [];
    return { ...saved, title: page.title, url: page.url, shelves };
  }
  if (m.action === "amend") return send({ ...m, action: "save" });
}

browser.runtime.onMessage.addListener((m, _, reply) => {
  answer(m).then(reply, () => reply({ ok: false, why: "app" }));
  return true;
});
