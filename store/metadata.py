"""App Store texts for Acervo. `python3 store/metadata.py` checks every limit and writes store/metadata.json."""
import json, os, re, sys
SITE = 'https://gwin14.github.io/acervo'
EULA = 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/'

FIELDS = {  # name, subtitle, keywords
 'en-US': ('Bookmark Manager - Acervo', 'Read Later & Link Organizer', 'save,article,reader,rss,feed,web,clipper,saver,watchlist,media,tracker,mood,board,podcast,book,movie'),
 'en-GB': ('Bookmark & RSS Reader - Acervo', 'Mood Board, Links & Watchlist', 'reading,list,save,article,later,manager,organiser,wishlist,media,tracker,web,clipper,feed,book,film'),
 'pt-BR': ('Bookmark e Links - Acervo', 'Minha Biblioteca e Ler Depois', 'salvar,artigo,favorito,leitor,rss,lista,leitura,estante,livro,filme,desejo,podcast,feed,manager,nota'),
 'es-ES': ('Bookmark Organizador - Acervo', 'Mi Biblioteca y Leer Después', 'enlace,link,guardar,artículo,lista,deseos,lectura,rss,noticias,lector,feed,favorito,libro,película'),
 'es-MX': ('Bookmark y Links - Acervo', 'Mi Biblioteca, Organizador', 'guardar,enlace,leer,después,lista,deseos,lectura,artículo,lector,rss,feed,favorito,libro,película'),
 'fr-FR': ('Marque page, Flux RSS - Acervo', 'Ma Bibliothèque de Lecture', 'bookmark,lien,article,lire,tard,lecteur,liste,souhait,favori,sauvegarder,film,livre,série,podcast'),
 'de-DE': ('RSS Reader & Bookmark - Acervo', 'Leseliste, Merkliste, Links', 'wunschliste,watchlist,bibliothek,feed,manager,artikel,speichern,später,lesen,lesezeichen,buch,film'),
 'it':    ('Feed RSS e Bookmark - Acervo', 'La Mia Libreria di Link', 'salva,articolo,leggere,dopo,lettore,biblioteca,lista,desideri,segnalibri,preferiti,libro,film,serie'),
}
PROMO = {
 'en': 'Save links, articles, books, films, music and ideas on a shelf of your own. Free, with no limit on what you save, and synced through your iCloud.',
 'pt': 'Guarde links, artigos, livros, filmes, música e ideias numa estante só sua. Grátis, sem limite do que guardar, e sincronizado pelo seu iCloud.',
 'es': 'Guarda enlaces, artículos, libros, películas, música e ideas en una estantería tuya. Gratis, sin límite de lo que guardas y en tu iCloud.',
 'fr': 'Liens, articles, livres, films, musique et idées sur une étagère à vous. Gratuit, sans limite d’enregistrement, synchronisé par votre iCloud.',
 'de': 'Sichere Links, Artikel, Bücher, Filme, Musik und Ideen in deinem eigenen Regal. Gratis, ohne Obergrenze und über dein iCloud synchronisiert.',
 'it': 'Salva link, articoli, libri, film, musica e idee su uno scaffale tutto tuo. Gratis, senza limiti a ciò che salvi, sincronizzato con iCloud.',
}
DESC = {
'en': '''Acervo is a bookmark manager where everything you save looks like what it is. Records sit in their sleeves, books have spines, films come as tickets and articles open ready to read.

SAVE FROM ANY APP
• Tap Share and choose Acervo. The link is saved.
• Acervo finds the title, the cover and the type for you.
• Save photos, notes, quotes and code too.
• Use the Safari extension, widgets and Shortcuts.

READ LATER, WITHOUT THE CLUTTER
• Clean reader with fonts, themes and text size.
• Highlight passages and keep your own notes.
• Listen to any article read aloud.
• Saved articles open offline.

FOLLOW WHAT YOU LIKE
• RSS reader for blogs, newsletters, YouTube channels and podcasts.
• Paste a page address and Acervo finds the feed.

FIND IT AGAIN
• Search titles, full text, tags, notes and cover colors.
• Search the words inside your images.
• Rediscover things you saved a while ago.

ORGANIZE YOUR WAY
• Collections for a trip, a renovation or a reading list.
• Watchlist, wishlist and mood board in one place.
• Browse catalogs of books, films, shows, games and music, and save in one tap.

PRIVATE BY DESIGN
• No account and no ads.
• Your library stays on your device and in your own iCloud.
• Summaries, tags and answers run on your device with Apple Intelligence, on supported devices.
• Lock the library with Face ID.
• Import your bookmarks, and export everything whenever you want.

FREE FOREVER
Unlimited saves, the reader, listening, search, iCloud sync, widgets, extensions, import and export. You also get 3 collections, 5 feeds and 5 questions a month.

ACERVO PRO
• As many collections, feeds and questions as you like
• Smart collections that fill themselves
• Collections shared with other people. Whoever you invite pays nothing.
• A special stamp on your library card
If you ever leave Pro, everything you made stays yours.

Acervo Pro is available monthly, yearly or as a one-time purchase. The yearly plan starts with a free trial for new subscribers. Payment is charged to your Apple Account. Subscriptions renew automatically unless canceled at least 24 hours before the end of the period. Manage or cancel in your App Store account settings.''',
'pt': '''O Acervo é um app de bookmark em que cada coisa guardada tem a cara do que ela é. Discos ficam na capa, livros têm lombada, filmes viram ingresso e artigos abrem prontos para ler.

SALVE DE QUALQUER APP
• Toque em Compartilhar e escolha Acervo. O link está guardado.
• O Acervo descobre o título, a capa e o tipo.
• Guarde também fotos, notas, citações e código.
• Use a extensão do Safari, os widgets e os Atalhos.

LEIA DEPOIS, SEM DISTRAÇÃO
• Leitor limpo, com fontes, temas e tamanho de texto.
• Destaque trechos e escreva suas notas.
• Ouça qualquer artigo em voz alta.
• Artigos guardados abrem sem internet.

SIGA O QUE VOCÊ GOSTA
• Leitor RSS para blogs, newsletters, canais do YouTube e podcasts.
• Cole o endereço de uma página e o Acervo encontra o feed.

ENCONTRE DE NOVO
• Busque por título, texto completo, tag, nota e cor da capa.
• Busque até as palavras que estão dentro das imagens.
• Redescubra o que você guardou há um tempo.

ORGANIZE DO SEU JEITO
• Coleções para uma viagem, uma reforma ou uma lista de leitura.
• Lista de filmes, lista de desejos e mural de ideias num só lugar.
• Explore catálogos de livros, filmes, séries, jogos e música, e guarde com um toque.

SUA BIBLIOTECA É SÓ SUA
• Sem conta e sem anúncios.
• Tudo fica no seu aparelho e no seu próprio iCloud.
• Resumos, tags e respostas funcionam no aparelho com a Apple Intelligence, em aparelhos compatíveis.
• Bloqueie a biblioteca com o Face ID.
• Importe seus favoritos e exporte tudo quando quiser.

GRÁTIS PARA SEMPRE
Itens sem limite, leitor, leitura em voz alta, busca, iCloud, widgets, extensões, importação e exportação. Você também tem 3 coleções, 5 feeds e 5 perguntas por mês.

ACERVO PRO
• Quantas coleções, feeds e perguntas quiser
• Coleções inteligentes, que se arrumam sozinhas
• Coleções divididas com outras pessoas. Quem recebe o convite não paga nada.
• Um carimbo especial na sua carteirinha
Se um dia você sair do Pro, tudo o que criou continua seu.

O Acervo Pro pode ser mensal, anual ou de compra única. O plano anual começa com um teste grátis para novos assinantes. O pagamento é cobrado na sua Conta Apple. As assinaturas são renovadas automaticamente, a menos que sejam canceladas pelo menos 24 horas antes do fim do período. Gerencie ou cancele nos ajustes da sua conta da App Store.''',
'es': '''Acervo es una app de bookmarks donde cada cosa que guardas tiene el aspecto de lo que es. Los discos van en su funda, los libros tienen lomo, las películas son entradas de cine y los artículos se abren listos para leer.

GUARDA DESDE CUALQUIER APP
• Toca Compartir y elige Acervo. El enlace ya está guardado.
• Acervo encuentra el título, la portada y el tipo.
• Guarda también fotos, notas, citas y código.
• Usa la extensión de Safari, los widgets y los Atajos.

LEE DESPUÉS, SIN DISTRACCIONES
• Lector limpio, con fuentes, temas y tamaño de texto.
• Resalta fragmentos y escribe tus notas.
• Escucha cualquier artículo en voz alta.
• Los artículos guardados se abren sin internet.

SIGUE LO QUE TE GUSTA
• Lector RSS para blogs, newsletters, canales de YouTube y podcasts.
• Pega la dirección de una página y Acervo encuentra el feed.

VUELVE A ENCONTRARLO
• Busca por título, texto completo, etiqueta, nota y color de portada.
• Busca incluso las palabras que hay dentro de tus imágenes.
• Redescubre lo que guardaste hace tiempo.

ORGANIZA A TU MANERA
• Colecciones para un viaje, una reforma o una lista de lectura.
• Películas por ver, lista de deseos y tablero de ideas en un solo lugar.
• Explora catálogos de libros, películas, series, juegos y música, y guarda con un toque.

TU BIBLIOTECA ES SOLO TUYA
• Sin cuenta y sin anuncios.
• Todo se queda en tu dispositivo y en tu propio iCloud.
• Los resúmenes, las etiquetas y las respuestas funcionan en el dispositivo con Apple Intelligence, en dispositivos compatibles.
• Bloquea la biblioteca con Face ID.
• Importa tus favoritos y exporta todo cuando quieras.

GRATIS PARA SIEMPRE
Elementos sin límite, lector, lectura en voz alta, búsqueda, iCloud, widgets, extensiones, importación y exportación. También tienes 3 colecciones, 5 feeds y 5 preguntas al mes.

ACERVO PRO
• Todas las colecciones, feeds y preguntas que quieras
• Colecciones inteligentes, que se ordenan solas
• Colecciones compartidas con otras personas. Quien recibe la invitación no paga nada.
• Un sello especial en tu carné de lector
Si algún día dejas Pro, todo lo que creaste sigue siendo tuyo.

Acervo Pro puede ser mensual, anual o de compra única. El plan anual empieza con una prueba gratis para nuevos suscriptores. El pago se carga a tu cuenta de Apple. Las suscripciones se renuevan automáticamente salvo que se cancelen al menos 24 horas antes del final del período. Gestiona o cancela en los ajustes de tu cuenta de la App Store.''',
'fr': '''Acervo est une app de marque-pages où chaque chose garde son allure. Les disques sont dans leur pochette, les livres ont un dos, les films deviennent des tickets et les articles s’ouvrent prêts à lire.

ENREGISTREZ DEPUIS N’IMPORTE QUELLE APP
• Touchez Partager et choisissez Acervo. Le lien est enregistré.
• Acervo trouve le titre, la couverture et le type.
• Gardez aussi photos, notes, citations et code.
• Utilisez l’extension Safari, les widgets et les Raccourcis.

LISEZ PLUS TARD, SANS DISTRACTION
• Lecteur épuré, avec polices, thèmes et taille du texte.
• Surlignez des passages et ajoutez vos notes.
• Écoutez n’importe quel article à voix haute.
• Les articles enregistrés s’ouvrent hors ligne.

SUIVEZ CE QUE VOUS AIMEZ
• Lecteur de flux RSS pour blogs, newsletters, chaînes YouTube et podcasts.
• Collez l’adresse d’une page, Acervo trouve son flux.

RETROUVEZ TOUT
• Cherchez par titre, texte intégral, tag, note et couleur de couverture.
• Cherchez même les mots présents dans vos images.
• Redécouvrez ce que vous avez enregistré il y a un moment.

ORGANISEZ À VOTRE FAÇON
• Des collections pour un voyage, des travaux ou une liste de lecture.
• Films à voir, liste d’envies et tableau d’inspiration au même endroit.
• Parcourez des catalogues de livres, films, séries, jeux et musique, et enregistrez d’un geste.

UNE BIBLIOTHÈQUE RIEN QU’À VOUS
• Ni compte, ni publicité.
• Tout reste sur votre appareil et dans votre propre iCloud.
• Résumés, tags et réponses fonctionnent sur l’appareil avec Apple Intelligence, sur les appareils compatibles.
• Verrouillez la bibliothèque avec Face ID.
• Importez vos favoris et exportez tout quand vous voulez.

GRATUIT POUR TOUJOURS
Enregistrements illimités, lecteur, lecture à voix haute, recherche, iCloud, widgets, extensions, import et export. Vous avez aussi 3 collections, 5 flux et 5 questions par mois.

ACERVO PRO
• Autant de collections, de flux et de questions que vous voulez
• Des collections intelligentes qui se rangent seules
• Des collections partagées. La personne invitée ne paie rien.
• Un tampon spécial sur votre carte de lecteur
Si vous quittez Pro un jour, tout ce que vous avez créé reste à vous.

Acervo Pro existe en formule mensuelle, annuelle ou en achat unique. La formule annuelle commence par un essai gratuit pour les nouveaux abonnés. Le paiement est débité sur votre compte Apple. Les abonnements se renouvellent automatiquement sauf annulation au moins 24 heures avant la fin de la période. Gérez ou annulez dans les réglages de votre compte App Store.''',
'de': '''Acervo ist eine Bookmark-App, in der alles so aussieht, wie es ist. Platten stecken in der Hülle, Bücher haben einen Rücken, Filme werden zu Kinokarten und Artikel öffnen sich lesefertig.

AUS JEDER APP SICHERN
• Tippe auf Teilen und wähle Acervo. Der Link ist gesichert.
• Acervo findet Titel, Cover und Typ.
• Sichere auch Fotos, Notizen, Zitate und Code.
• Nutze die Safari-Erweiterung, Widgets und Kurzbefehle.

SPÄTER LESEN, OHNE ABLENKUNG
• Klarer Reader mit Schriften, Designs und Textgröße.
• Markiere Stellen und schreib eigene Notizen.
• Lass dir jeden Artikel vorlesen.
• Gesicherte Artikel öffnen sich offline.

FOLGE, WAS DIR GEFÄLLT
• RSS Reader für Blogs, Newsletter, YouTube-Kanäle und Podcasts.
• Füge die Adresse einer Seite ein, Acervo findet den Feed.

ALLES WIEDERFINDEN
• Suche nach Titel, Volltext, Tag, Notiz und Coverfarbe.
• Suche sogar die Wörter in deinen Bildern.
• Entdecke wieder, was du vor einer Weile gesichert hast.

ORDNE, WIE DU WILLST
• Sammlungen für eine Reise, eine Renovierung oder eine Leseliste.
• Watchlist, Wunschliste und Ideenwand an einem Ort.
• Stöbere in Katalogen für Bücher, Filme, Serien, Spiele und Musik und sichere mit einem Tipp.

DEINE BIBLIOTHEK GEHÖRT DIR
• Kein Konto, keine Werbung.
• Alles bleibt auf deinem Gerät und in deinem eigenen iCloud.
• Zusammenfassungen, Tags und Antworten laufen mit Apple Intelligence auf dem Gerät, sofern es unterstützt wird.
• Sperre die Bibliothek mit Face ID.
• Importiere deine Lesezeichen und exportiere alles, wann du willst.

FÜR IMMER GRATIS
Unbegrenzt sichern, Reader, Vorlesen, Suche, iCloud, Widgets, Erweiterungen, Import und Export. Dazu 3 Sammlungen, 5 Feeds und 5 Fragen pro Monat.

ACERVO PRO
• So viele Sammlungen, Feeds und Fragen, wie du willst
• Intelligente Sammlungen, die sich selbst ordnen
• Geteilte Sammlungen. Wer eingeladen wird, zahlt nichts.
• Ein besonderer Stempel auf deinem Leseausweis
Wenn du Pro einmal verlässt, bleibt alles, was du erstellt hast, deins.

Acervo Pro gibt es monatlich, jährlich oder als Einmalkauf. Das Jahresabo beginnt für neue Abonnenten mit einem kostenlosen Probezeitraum. Die Zahlung erfolgt über deinen Apple Account. Abos verlängern sich automatisch, wenn sie nicht mindestens 24 Stunden vor Ende des Zeitraums gekündigt werden. Verwalten und kündigen kannst du in den Einstellungen deines App Store-Accounts.''',
'it': '''Acervo è un’app di bookmark in cui ogni cosa ha il suo aspetto. I dischi stanno nella copertina, i libri hanno il dorso, i film diventano biglietti e gli articoli si aprono pronti da leggere.

SALVA DA QUALSIASI APP
• Tocca Condividi e scegli Acervo. Il link è salvato.
• Acervo trova il titolo, la copertina e il tipo.
• Salva anche foto, note, citazioni e codice.
• Usa l’estensione Safari, i widget e i Comandi Rapidi.

LEGGI DOPO, SENZA DISTRAZIONI
• Lettore pulito, con font, temi e dimensione del testo.
• Evidenzia passaggi e scrivi le tue note.
• Ascolta qualsiasi articolo ad alta voce.
• Gli articoli salvati si aprono senza internet.

SEGUI CIÒ CHE TI PIACE
• Lettore di feed RSS per blog, newsletter, canali YouTube e podcast.
• Incolla l’indirizzo di una pagina e Acervo trova il feed.

RITROVA TUTTO
• Cerca per titolo, testo completo, tag, nota e colore della copertina.
• Cerca perfino le parole dentro le immagini.
• Riscopri ciò che hai salvato tempo fa.

ORGANIZZA A MODO TUO
• Raccolte per un viaggio, una ristrutturazione o una lista di lettura.
• Film da vedere, lista dei desideri e bacheca di idee in un solo posto.
• Esplora cataloghi di libri, film, serie, giochi e musica, e salva con un tocco.

LA TUA LIBRERIA È SOLO TUA
• Nessun account e nessuna pubblicità.
• Tutto resta sul tuo dispositivo e nel tuo iCloud.
• Riassunti, tag e risposte funzionano sul dispositivo con Apple Intelligence, sui dispositivi compatibili.
• Blocca la libreria con Face ID.
• Importa i tuoi preferiti ed esporta tutto quando vuoi.

GRATIS PER SEMPRE
Elementi senza limiti, lettore, lettura ad alta voce, ricerca, iCloud, widget, estensioni, importazione ed esportazione. Hai anche 3 raccolte, 5 feed e 5 domande al mese.

ACERVO PRO
• Tutte le raccolte, i feed e le domande che vuoi
• Raccolte smart che si ordinano da sole
• Raccolte condivise con altre persone. Chi riceve l’invito non paga nulla.
• Un timbro speciale sulla tua tessera
Se un giorno lasci Pro, tutto ciò che hai creato resta tuo.

Acervo Pro può essere mensile, annuale o con acquisto unico. Il piano annuale inizia con una prova gratuita per i nuovi abbonati. Il pagamento viene addebitato sul tuo account Apple. Gli abbonamenti si rinnovano automaticamente se non vengono annullati almeno 24 ore prima della fine del periodo. Gestisci o annulla nelle impostazioni del tuo account App Store.''',
}
LEGAL = {'en': ('Terms of Use', 'Privacy Policy'), 'pt': ('Termos de Uso', 'Política de Privacidade'), 'es': ('Términos de uso', 'Política de privacidad'), 'fr': ('Conditions d’utilisation', 'Politique de confidentialité'), 'de': ('Nutzungsbedingungen', 'Datenschutz'), 'it': ('Condizioni d’uso', 'Informativa sulla privacy')}
# Subscription group and products: group name, then name (<=30... 35) and description (<=45..55) of each.
IAP = {
 'en': ('Acervo Pro', ('Pro Monthly', 'Unlimited collections, feeds and questions'), ('Pro Yearly', 'Unlimited collections, feeds and questions'), ('Pro Lifetime', 'All of Acervo Pro, paid once')),
 'pt': ('Acervo Pro', ('Pro Mensal', 'Coleções, feeds e perguntas sem limite'), ('Pro Anual', 'Coleções, feeds e perguntas sem limite'), ('Pro Vitalício', 'Todo o Acervo Pro, pago uma vez só')),
 'es': ('Acervo Pro', ('Pro Mensual', 'Colecciones, feeds y preguntas sin límite'), ('Pro Anual', 'Colecciones, feeds y preguntas sin límite'), ('Pro de por vida', 'Todo Acervo Pro con un solo pago')),
 'fr': ('Acervo Pro', ('Pro Mensuel', 'Collections, flux et questions illimités'), ('Pro Annuel', 'Collections, flux et questions illimités'), ('Pro à vie', 'Tout Acervo Pro, payé une seule fois')),
 'de': ('Acervo Pro', ('Pro Monatlich', 'Sammlungen, Feeds und Fragen ohne Limit'), ('Pro Jährlich', 'Sammlungen, Feeds und Fragen ohne Limit'), ('Pro für immer', 'Ganz Acervo Pro, einmal bezahlt')),
 'it': ('Acervo Pro', ('Pro Mensile', 'Raccolte, feed e domande senza limiti'), ('Pro Annuale', 'Raccolte, feed e domande senza limiti'), ('Pro a vita', 'Tutto Acervo Pro, pagato una volta')),
}
def build():
    out, bad = {}, 0
    for loc, (name, sub, kw) in FIELDS.items():
        l = loc[:2]; page = 'pt' if l == 'pt' else 'en'
        d = DESC[l] + f"\n\n{LEGAL[l][0]}: {EULA}\n{LEGAL[l][1]}: {SITE}/{page}/privacy.html"
        if loc == 'en-GB':
            for us, uk in (('colors', 'colours'), ('ORGANIZE', 'ORGANISE'), ('catalogs', 'catalogues'), ('canceled', 'cancelled')): d = d.replace(us, uk)
        if loc == 'es-MX':
            for es, mx in (('entradas de cine', 'boletos de cine'), ('una reforma', 'una remodelación'), ('carné de lector', 'credencial de lector'), ('se carga a', 'se cobra a'), ('salvo que se cancelen', 'a menos que se cancelen'), ('Gestiona o cancela en los ajustes', 'Administra o cancela en la configuración')):
                assert es in d, es
                d = d.replace(es, mx)
        words = [w for f in (name, sub, kw) for w in re.findall(r"\w+", f.lower()) if w not in ('e', 'y', 'de', 'di', 'la', 'ma', 'mi')]
        dup = {w for w in words if words.count(w) > 1 or (w + 's' in words and w not in ('la',))}
        ok = len(name) <= 30 and len(sub) <= 30 and len(kw) <= 100 and len(PROMO[l]) <= 170 and len(d) <= 4000 and not dup
        bad += not ok
        print('ok ' if ok else 'BAD', loc, f'name {len(name)} sub {len(sub)} kw {len(kw)} promo {len(PROMO[l])} desc {len(d)}', dup or '')
        out[loc] = dict(name=name, subtitle=sub, keywords=kw, promo=PROMO[l], description=d, support=f'{SITE}/{page}/support.html', privacy=f'{SITE}/{page}/privacy.html', marketing=f'{SITE}/', iap=IAP[l])
    for l, (g, *ps) in IAP.items():
        for n, s in ps:
            if len(n) > 30 or len(s) > 45: print('BAD iap', l, n, len(n), s, len(s)); bad += 1
    json.dump(out, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'metadata.json'), 'w'), ensure_ascii=False, indent=1)
    return bad
if __name__ == '__main__': sys.exit(1 if build() else 0)
