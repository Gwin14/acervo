const $ = (id) => document.getElementById(id);
const t = (k, ...a) => browser.i18n.getMessage(k, a);
$("note").placeholder = t("note");
$("done").textContent = t("done");
$("again").textContent = t("again");
$("date").textContent = new Date().toLocaleDateString(undefined, { day: "2-digit", month: "short" }).replace(/\./g, "").replace(" de ", " ").toUpperCase();

let saved = {};

async function run() {
  document.body.dataset.state = "saving";
  $("state").textContent = t("saving");
  $("title").textContent = "";
  try {
    const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
    saved = (await browser.runtime.sendMessage({ action: "open", tab: tab && { id: tab.id, url: tab.url, title: tab.title } })) || {};
  } catch {
    saved = {};
  }
  if (!saved.ok) {
    const notWeb = saved.why === "address";
    document.body.dataset.state = notWeb ? "refused" : "failed";
    $("state").textContent = t(notWeb ? "refused" : "failed");
    $("title").textContent = t(notWeb ? "refused_why" : "failed_why");
    return;
  }
  $("state").textContent = t("saved", saved.kind);
  $("title").textContent = saved.title || saved.url;
  $("shelf").replaceChildren(new Option(t("no_shelf"), ""), ...(saved.shelves || []).map((s) => new Option(s.name, s.id)));
  $("shelf").hidden = !(saved.shelves || []).length;
  document.body.dataset.state = "saved";
}

$("again").addEventListener("click", run);
$("more").addEventListener("submit", async (e) => {
  e.preventDefault();
  const shelf = $("shelf").value, note = $("note").value.trim();
  if (shelf || note) await browser.runtime.sendMessage({ action: "amend", id: saved.id, url: saved.url, title: saved.title, shelf, note });
  window.close();
});
run();
