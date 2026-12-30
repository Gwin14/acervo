"""Writes the support and privacy pages into docs/, served by GitHub Pages. Run: python3 store/site.py"""
from pathlib import Path

OUT = Path(__file__).parent.parent / "docs"
ISSUES = "https://github.com/Gwin14/acervo/issues"
EULA = "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"
CSS = """:root{--bg:#F1F2F2;--panel:#fff;--fg:#1C1E1E;--muted:#5A5F5F;--line:#D9DCDC;--accent:#1D6A4B}
@media (prefers-color-scheme:dark){:root{--bg:#121414;--panel:#1C1F1F;--fg:#ECEEED;--muted:#A3A9A8;--line:#2E3232;--accent:#5DBE91}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:17px/1.55 -apple-system,BlinkMacSystemFont,"SF Pro Text","Helvetica Neue",Arial,sans-serif}
main{max-width:680px;margin:0 auto;padding:48px 20px 72px}h1{font-size:34px;line-height:1.15;letter-spacing:-.02em;margin:0 0 6px}
h2{font-size:19px;margin:32px 0 6px}p{margin:0 0 10px}.muted{color:var(--muted);font-size:15px}a{color:var(--accent)}
nav{display:flex;gap:16px;flex-wrap:wrap;font-size:15px;margin-bottom:40px}nav a{color:var(--muted);text-decoration:none;padding:4px 0}nav a[aria-current]{color:var(--fg);font-weight:600}
footer{margin-top:48px;padding-top:16px;border-top:1px solid var(--line)}li{margin:0 0 6px}ul{padding-left:20px;margin:0 0 10px}"""

NAV = {"en": ("Acervo", "Support", "Privacy", "Português"), "pt": ("Acervo", "Suporte", "Privacidade", "English")}


def page(lang, name, title, intro, sections):
    home, sup, priv, other = NAV[lang]
    o = "pt" if lang == "en" else "en"
    cur = lambda n: ' aria-current="page"' if n == name else ""
    nav = (f'<nav><a href="index.html"{cur("index")}>{home}</a><a href="support.html"{cur("support")}>{sup}</a>'
           f'<a href="privacy.html"{cur("privacy")}>{priv}</a><a href="../{o}/{name}.html" lang="{o}">{other}</a></nav>')
    body = "".join(f"<h2>{h}</h2>\n{t}\n" for h, t in sections)
    q = "Questions" if lang == "en" else "Dúvidas"
    tab = title if name == "index" else f"Acervo: {title}"
    html = (f'<!doctype html>\n<html lang="{"pt-BR" if lang == "pt" else "en"}"><head><meta charset="utf-8">'
            f'<meta name="viewport" content="width=device-width,initial-scale=1"><title>{tab}</title><style>{CSS}</style></head>'
            f'<body><main>{nav}\n<h1>{title}</h1>\n{intro}\n{body}<footer class="muted">{q}: <a href="{ISSUES}">{ISSUES[8:]}</a></footer></main></body></html>\n')
    p = OUT / lang / f"{name}.html"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(html, encoding="utf-8")


P = lambda *t: "".join(f"<p>{x}</p>" for x in t)
UL = lambda *t: "<ul>" + "".join(f"<li>{x}</li>" for x in t) + "</ul>"

# English
page("en", "index", "Acervo", P("A place for the links, articles, books, films, music and notes you want to keep. For iPhone and iPad."), [
    ("Free", P("Saving, reading, listening, searching and iCloud sync have no limits. The free plan also includes 3 collections, 5 feeds and 5 questions a month.")),
    ("Acervo Pro", P("Unlimited collections, feeds and questions, plus smart collections and sharing. Monthly, yearly or paid once.")),
    ("Help", P('See <a href="support.html">support</a> and the <a href="privacy.html">privacy policy</a>.')),
])
page("en", "support", "Support", P(f'Something not working, or an idea to share? Open a message at <a href="{ISSUES}">{ISSUES[8:]}</a>. That page is public, so leave out personal details.'), [
    ("How do I save something?", P("Tap Share in Safari or any other app and choose Acervo. You can also paste a link inside the app, or save a page with the Safari extension.")),
    ("My items are not on my other device", P("Both devices need the same Apple Account, with iCloud on for Acervo. In Acervo, open Settings › iCloud to see the state of the sync.")),
    ("Why can’t I ask questions?", P("Questions are answered by Apple Intelligence on your device. They need a compatible device with Apple Intelligence turned on.")),
    ("Import and export", P("Settings › Import and export. You can export everything at any time as JSON, HTML, CSV, Markdown or OPML, on the free plan too.")),
    ("Cancel or change the subscription", P("Open Settings on your device, tap your name, then Subscriptions › Acervo. In a trial, cancel at least 24 hours before it ends to avoid the charge.")),
    ("I bought Pro and it is not active", P("In Acervo, open Settings and tap Restore Purchases, using the same Apple Account you bought it with.")),
    ("Refunds", P('Apple handles refunds at <a href="https://reportaproblem.apple.com">reportaproblem.apple.com</a>.')),
    ("What happens if I leave Pro?", P("Everything you created stays yours, open and editable. The limits only apply to creating new things.")),
])
page("en", "privacy", "Privacy Policy", '<p class="muted">Last updated: December 29, 2026</p>', [
    ("Summary", P("Acervo has no account, no ads and no tracking. What you save stays on your device and in your own iCloud. The developer does not receive it.")),
    ("Your library", P("Links, articles, notes, highlights and images are stored on your device. If iCloud is on, they are also stored in your private iCloud space, run by Apple, to sync your devices. The developer cannot see that space.",
                       "Acervo also adds your items to the search of your own device, so you can find them there.")),
    ("Shared collections", P("Sharing a collection is optional and uses iCloud. The people you invite can see the items in that collection, and the name of your Apple Account as iCloud shows it. If you choose to let anyone with the link in, whoever has the link can open and change it. You can stop sharing at any time.")),
    ("Links, feeds and catalogues", P("To show the title, cover and text of what you save, your device connects directly to the site of the link. Feeds are loaded from their own sites. When you search for a book, film, series, game, song or podcast, the words you type go to the public service that holds that information, such as Apple, Open Library, TVmaze, Wikipedia, Wikidata, Steam or GitHub.",
                                        "Embedded videos and posts are loaded from the service that hosts them, such as YouTube or Vimeo. These services receive your IP address, as with any visit to a site, and follow their own policies. None of this goes through a server of the developer.")),
    ("Apple Intelligence", P("Summaries, tag suggestions and answers are made on your device by Apple’s model. Your library is not sent anywhere for this.")),
    ("Purchases", P("Acervo Pro is optional. Apple processes the payment, and the developer never sees your card or your Apple Account.",
                    "To know which plan is active, Acervo uses RevenueCat. The app contacts RevenueCat when it opens, even if you have not bought anything. RevenueCat receives a random anonymous ID created for the app, your Acervo purchase history, the app and system version, and your approximate country. It does not receive your name, your email or anything from your library.",
                    f'See the <a href="https://www.revenuecat.com/privacy">RevenueCat privacy policy</a>. Purchases follow <a href="{EULA}">Apple’s standard terms of use</a>.')),
    ("Face ID and notifications", P("The lock uses Face ID or Touch ID from the system; Acervo never receives your biometric data. The notice about the end of a trial is scheduled on your device, only if you ask for it.")),
    ("Your data, your choice", UL("<b>Export:</b> Settings › Import and export.", "<b>Delete:</b> delete items and empty the Trash in the app. To remove the copy in iCloud, open Settings on your device, tap your name, then iCloud › Manage Storage › Acervo.", "<b>Purchase record:</b> to delete the anonymous record at RevenueCat, contact the developer. This does not cancel a subscription.")),
    ("Children", P("Acervo does not knowingly collect data from children.")),
    ("Changes", P("If this policy changes, the new version appears on this page with a new date.")),
])

# Português
page("pt", "index", "Acervo", P("Um lugar para os links, artigos, livros, filmes, músicas e notas que você quer guardar. Para iPhone e iPad."), [
    ("Grátis", P("Guardar, ler, ouvir, buscar e sincronizar pelo iCloud não têm limite. O plano grátis também inclui 3 coleções, 5 feeds e 5 perguntas por mês.")),
    ("Acervo Pro", P("Coleções, feeds e perguntas sem limite, coleções inteligentes e compartilhamento. Mensal, anual ou pago uma vez só.")),
    ("Ajuda", P('Veja o <a href="support.html">suporte</a> e a <a href="privacy.html">política de privacidade</a>.')),
])
page("pt", "support", "Suporte", P(f'Algo não funcionou ou você tem uma ideia? Abra uma mensagem em <a href="{ISSUES}">{ISSUES[8:]}</a>. Essa página é pública, então não inclua dados pessoais.'), [
    ("Como guardo alguma coisa?", P("Toque em Compartilhar no Safari ou em outro app e escolha Acervo. Você também pode colar um link no app ou guardar a página pela extensão do Safari.")),
    ("Meus itens não aparecem no outro aparelho", P("Os dois aparelhos precisam da mesma Conta Apple, com o iCloud ligado para o Acervo. No Acervo, abra Ajustes › iCloud para ver o estado da sincronização.")),
    ("Por que não consigo fazer perguntas?", P("Quem responde é a Apple Intelligence, no próprio aparelho. É preciso um aparelho compatível, com a Apple Intelligence ligada.")),
    ("Importar e exportar", P("Ajustes › Importar e exportar. Você pode exportar tudo quando quiser em JSON, HTML, CSV, Markdown ou OPML, também no plano grátis.")),
    ("Cancelar ou mudar a assinatura", P("Abra os Ajustes do aparelho, toque no seu nome e depois em Assinaturas › Acervo. No teste grátis, cancele pelo menos 24 horas antes do fim para não ser cobrado.")),
    ("Comprei o Pro e ele não está ativo", P("No Acervo, abra Ajustes e toque em Restaurar compras, com a mesma Conta Apple da compra.")),
    ("Reembolso", P('A Apple cuida dos reembolsos em <a href="https://reportaproblem.apple.com">reportaproblem.apple.com</a>.')),
    ("E se eu sair do Pro?", P("Tudo o que você criou continua seu, aberto e editável. Os limites valem só para criar coisas novas.")),
])
page("pt", "privacy", "Política de Privacidade", '<p class="muted">Última atualização: 29 de dezembro de 2026</p>', [
    ("Resumo", P("O Acervo não tem conta, anúncios nem rastreamento. O que você guarda fica no seu aparelho e no seu próprio iCloud. O desenvolvedor não recebe nada disso.")),
    ("Sua biblioteca", P("Links, artigos, notas, trechos e imagens ficam no aparelho. Com o iCloud ligado, ficam também no seu espaço particular do iCloud, mantido pela Apple, para sincronizar seus aparelhos. O desenvolvedor não tem acesso a esse espaço.",
                         "O Acervo também inclui seus itens na busca do próprio aparelho, para você encontrá-los por lá.")),
    ("Coleções compartilhadas", P("Compartilhar uma coleção é opcional e usa o iCloud. Quem você convida vê os itens daquela coleção e o nome da sua Conta Apple, como o iCloud mostra. Se você liberar para qualquer pessoa com o link, quem tiver o link pode abrir e alterar. Você pode parar de compartilhar quando quiser.")),
    ("Links, feeds e catálogos", P("Para mostrar título, capa e texto do que você guarda, o aparelho se conecta direto ao site do link. Os feeds são carregados dos próprios sites. Quando você procura um livro, filme, série, jogo, música ou podcast, as palavras digitadas vão para o serviço público que tem essa informação, como Apple, Open Library, TVmaze, Wikipedia, Wikidata, Steam ou GitHub.",
                                   "Vídeos e posts incorporados são carregados do serviço que os hospeda, como YouTube ou Vimeo. Esses serviços recebem seu endereço IP, como em qualquer visita a um site, e seguem as próprias políticas. Nada disso passa por um servidor do desenvolvedor.")),
    ("Apple Intelligence", P("Resumos, sugestões de etiquetas e respostas são feitos no aparelho, pelo modelo da Apple. Sua biblioteca não é enviada a lugar nenhum para isso.")),
    ("Compras", P("O Acervo Pro é opcional. A Apple processa o pagamento, e o desenvolvedor nunca vê seu cartão nem sua Conta Apple.",
                  "Para saber qual plano está ativo, o Acervo usa o RevenueCat. O app fala com o RevenueCat quando abre, mesmo que você não tenha comprado nada. O RevenueCat recebe um identificador anônimo e aleatório criado para o app, seu histórico de compras do Acervo, a versão do app e do sistema e o país aproximado. Não recebe seu nome, seu e-mail nem nada da sua biblioteca.",
                  f'Veja a <a href="https://www.revenuecat.com/privacy">política de privacidade do RevenueCat</a>. As compras seguem os <a href="{EULA}">termos de uso padrão da Apple</a>.')),
    ("Face ID e notificações", P("A tranca usa o Face ID ou o Touch ID do sistema; o Acervo nunca recebe seus dados biométricos. O aviso de fim do teste é agendado no aparelho, só se você pedir.")),
    ("Seus dados, sua escolha", UL("<b>Exportar:</b> Ajustes › Importar e exportar.", "<b>Apagar:</b> apague os itens e esvazie o Lixo no app. Para remover a cópia do iCloud, abra os Ajustes do aparelho, toque no seu nome e em iCloud › Gerenciar Armazenamento › Acervo.", "<b>Registro de compra:</b> para apagar o registro anônimo no RevenueCat, fale com o desenvolvedor. Isso não cancela a assinatura.")),
    ("Crianças", P("O Acervo não coleta dados de crianças de forma intencional.")),
    ("Mudanças", P("Se esta política mudar, a nova versão aparece nesta página com a nova data.")),
])

(OUT / "index.html").write_text('<!doctype html>\n<html lang="en"><head><meta charset="utf-8"><title>Acervo</title><meta http-equiv="refresh" content="0;url=en/index.html"><script>if((navigator.language||"").toLowerCase().startsWith("pt"))location.replace("pt/index.html")</script></head><body><a href="en/index.html">Acervo</a></body></html>\n', encoding="utf-8")
print(*sorted(str(p.relative_to(OUT)) for p in OUT.rglob("*.html")), sep="\n")
