"""Writes one library per language for the App Store pictures: python3 store/showcase/make.py"""
import json, os
HERE = os.path.dirname(os.path.abspath(__file__))
L = ['en', 'pt', 'es', 'fr', 'de', 'it']
def t(*v): return dict(zip(L, v)) if len(v) > 1 else dict.fromkeys(L, v[0])

READER = t('Nora Ellis', 'Nina Prado', 'Clara Vidal', 'Louise Morel', 'Lena Vogt', 'Giulia Conti')
SHELVES = [
 (t('Living room', 'Sala nova', 'Sala nueva', 'Salon', 'Wohnzimmer', 'Salotto'), 'sofa', None),
 (t('Sea', 'Mar', 'Mar', 'Mer', 'Meer', 'Mare'), 'water.waves', None),
 (t('Read this winter', 'Ler nas férias', 'Leer este invierno', 'À lire cet hiver', 'Winterlektüre', 'Letture d’inverno'), 'books.vertical', None),
 (t('Space', 'Espaço', 'Espacio', 'Espace', 'Weltraum', 'Spazio'), 'moon.stars', None),
 (t('Soundtrack', 'Trilha sonora', 'Banda sonora', 'Bande-son', 'Soundtrack', 'Colonna sonora'), 'headphones', {'kinds': ['music', 'podcast']}),
 (t('Paintings', 'Pinturas', 'Pinturas', 'Peintures', 'Gemälde', 'Dipinti'), 'photo.artframe', None),
]
ART = t('art', 'arte', 'arte', 'art', 'kunst', 'arte'); HOME = t('home', 'casa', 'casa', 'maison', 'zuhause', 'casa'); SEA = t('sea', 'mar', 'mar', 'mer', 'meer', 'mare')
HISTORY = t('history', 'história', 'historia', 'histoire', 'geschichte', 'storia'); SPACE = t('space', 'espaço', 'espacio', 'espace', 'weltraum', 'spazio'); CLASSIC = t('classic', 'clássico', 'clásico', 'classique', 'klassiker', 'classico')

ARTICLE = [
 ('p', t('Every ship that docked in Alexandria was searched. Not for gold or spices, but for books.',
         'Todo navio que atracava em Alexandria era revistado. Ninguém procurava ouro nem especiarias, e sim livros.',
         'Todo barco que atracaba en Alejandría era registrado. Nadie buscaba oro ni especias, sino libros.',
         'Chaque navire qui accostait à Alexandrie était fouillé. On n’y cherchait ni or ni épices, mais des livres.',
         'Jedes Schiff, das in Alexandria anlegte, wurde durchsucht. Nicht nach Gold oder Gewürzen, sondern nach Büchern.',
         'Ogni nave che attraccava ad Alessandria veniva perquisita. Nessuno cercava oro o spezie, ma libri.')),
 ('p', t('Scrolls found on board went to the scribes, who copied them line by line. The copy returned to the ship. The original often stayed on the shelf.',
         'Os rolos encontrados a bordo iam para os escribas, que os copiavam linha por linha. A cópia voltava para o navio. O original muitas vezes ficava na estante.',
         'Los rollos hallados a bordo iban a los escribas, que los copiaban línea por línea. La copia volvía al barco. El original solía quedarse en la estantería.',
         'Les rouleaux trouvés à bord allaient aux scribes, qui les recopiaient ligne par ligne. La copie repartait avec le navire. L’original restait souvent sur l’étagère.',
         'Die Schriftrollen an Bord kamen zu den Schreibern, die sie Zeile für Zeile kopierten. Die Kopie ging zurück aufs Schiff. Das Original blieb oft im Regal.',
         'I rotoli trovati a bordo andavano agli scribi, che li copiavano riga per riga. La copia tornava sulla nave. L’originale restava spesso sullo scaffale.')),
 ('h', t('A shelf for everything', 'Uma estante para tudo', 'Una estantería para todo', 'Une étagère pour tout', 'Ein Regal für alles', 'Uno scaffale per tutto')),
 ('p', t('The library kept poems next to maps, recipes next to star charts. What mattered was finding each one again.',
         'A biblioteca guardava poemas ao lado de mapas, receitas ao lado de cartas do céu. O que importava era encontrar cada um de novo.',
         'La biblioteca guardaba poemas junto a mapas, recetas junto a cartas del cielo. Lo importante era volver a encontrar cada cosa.',
         'La bibliothèque rangeait les poèmes près des cartes, les recettes près des cartes du ciel. L’important était de retrouver chaque chose.',
         'Die Bibliothek bewahrte Gedichte neben Landkarten auf, Rezepte neben Sternkarten. Wichtig war, alles wiederzufinden.',
         'La biblioteca teneva poesie accanto alle mappe, ricette accanto alle carte del cielo. Contava ritrovare ogni cosa.')),
 ('p', t('The poet Callimachus is remembered for the answer: a catalog that described the collection, author by author.',
         'O poeta Calímaco é lembrado pela resposta: um catálogo que descrevia o acervo, autor por autor.',
         'Al poeta Calímaco se le recuerda por la respuesta: un catálogo que describía la colección, autor por autor.',
         'Le poète Callimaque reste connu pour la réponse : un catalogue qui décrivait la collection, auteur par auteur.',
         'Der Dichter Kallimachos ist für die Antwort bekannt: ein Katalog, der die Sammlung Autor für Autor beschrieb.',
         'Il poeta Callimaco è ricordato per la risposta: un catalogo che descriveva la raccolta, autore per autore.')),
]
CODE = 'func masonry(_ items: [Item], columns: Int) -> [[Item]] {\n    var out = Array(repeating: [Item](), count: columns)\n    for (i, item) in items.enumerated() {\n        out[i % columns].append(item)\n    }\n    return out\n}'

def items(l):
    g = lambda d: d[l]
    return [
     dict(kind='music', title='La Mer', subtitle='Claude Debussy', image='wave', tags=[g(SEA), g(CLASSIC)], hours=1, favorite=True, shelves=[1], url='https://music.example/la-mer', meta={'year': 1905, 'trackCount': 3}),
     dict(kind='article', title=g(t('The city that kept every book in the world', 'A cidade que guardava todos os livros do mundo', 'La ciudad que guardaba todos los libros del mundo', 'La ville qui gardait tous les livres du monde', 'Die Stadt, die alle Bücher der Welt bewahrte', 'La città che custodiva tutti i libri del mondo')),
          subtitle='Marta Reis', site=g(t('The Reading Room', 'Sala de Leitura', 'Sala de Lectura', 'La Salle de lecture', 'Der Lesesaal', 'Sala di lettura')), excerpt=ARTICLE[1][1][l], image='alexandria', tags=[g(HISTORY)], hours=3, shelves=[2], url='https://reading.example/alexandria', later=True, meta={'readingMinutes': 1},
          summary=g(t('How Alexandria copied the books of every ship that docked, and how a poet’s catalog kept them findable.', 'Como Alexandria copiava os livros de cada navio, e como o catálogo de um poeta ajudava a encontrá-los.', 'Cómo Alejandría copiaba los libros de cada barco, y cómo el catálogo de un poeta ayudaba a encontrarlos.', 'Comment Alexandrie copiait les livres de chaque navire, et comment le catalogue d’un poète aidait à les retrouver.', 'Wie Alexandria die Bücher jedes Schiffs kopierte und der Katalog eines Dichters half, sie wiederzufinden.', 'Come Alessandria copiava i libri di ogni nave, e come il catalogo di un poeta aiutava a ritrovarli.')),
          article=[['i', 'alexandria-wide', '', '1.787']] + [[k, v[l]] for k, v in ARTICLE], highlight=4),
     dict(kind='movie', title='Metropolis', subtitle='Fritz Lang', image='metropolis', tags=[g(CLASSIC)], hours=6, favorite=True, url='https://film.example/metropolis', meta={'year': 1927, 'durationSeconds': 9180, 'director': 'Fritz Lang'}),
     dict(kind='book', title=g(t('Alice’s Adventures in Wonderland', 'Alice no País das Maravilhas', 'Alicia en el país de las maravillas', 'Alice au pays des merveilles', 'Alice im Wunderland', 'Alice nel paese delle meraviglie')), subtitle='Lewis Carroll', image='alice', tags=[g(CLASSIC)], hours=9, shelves=[2], url='https://books.example/alice', meta={'year': 1865, 'pageCount': 192}),
     dict(kind='note', title=g(t('Ideas for the living room', 'Ideias para a sala', 'Ideas para la sala', 'Idées pour le salon', 'Ideen fürs Wohnzimmer', 'Idee per il salotto')), body=g(t('Paint the back wall dark green. Swap the lamp for a paper one. Measure the shelf first.', 'Pintar a parede do fundo de verde escuro. Trocar a luminária por uma de papel. Medir a estante antes.', 'Pintar la pared del fondo de verde oscuro. Cambiar la lámpara por una de papel. Medir antes la estantería.', 'Peindre le mur du fond en vert foncé. Remplacer la lampe par une en papier. Mesurer l’étagère avant.', 'Die hintere Wand dunkelgrün streichen. Papierlampe statt der alten. Vorher das Regal messen.', 'Dipingere la parete di fondo di verde scuro. Una lampada di carta. Prima misurare lo scaffale.')), tags=[g(HOME)], hours=12, shelves=[0]),
     dict(kind='video', title=g(t('Our planet, seen from Apollo 17', 'Nosso planeta visto da Apollo 17', 'Nuestro planeta desde el Apolo 17', 'Notre planète vue d’Apollo 17', 'Unser Planet, von Apollo 17 aus', 'Il nostro pianeta visto da Apollo 17')), subtitle='Orbit Archive', image='earth', tags=[g(SPACE)], hours=20, later=True, shelves=[3], url='https://video.example/earth', meta={'durationSeconds': 754}),
     dict(kind='image', title=g(t('Almond Blossom', 'Amendoeira em flor', 'Almendro en flor', 'Amandier en fleurs', 'Mandelblüte', 'Mandorlo in fiore')), subtitle='Vincent van Gogh', image='almond', tags=[g(ART), g(HOME)], hours=26, shelves=[0, 5], favorite=True),
     dict(kind='game', title=g(t('Red Mountain', 'Montanha Vermelha', 'Montaña Roja', 'Montagne rouge', 'Roter Berg', 'Montagna Rossa')), image='fuji', tags=[g(t('puzzle', 'quebra-cabeça', 'puzle', 'puzzle', 'puzzle', 'puzzle'))], hours=32, url='https://games.example/red-mountain', meta={'platform': 'Mac, iPhone', 'year': 2026}),
     dict(kind='product', title=g(t('Bentwood chair', 'Cadeira de madeira curvada', 'Silla de madera curvada', 'Chaise en bois courbé', 'Bugholzstuhl', 'Sedia in legno curvato')), subtitle='Vienna', image='chair', tags=[g(HOME)], hours=40, shelves=[0], url='https://shop.example/chair', meta={'price': g(t('$240', 'R$ 1.290', '229 €', '229 €', '229 €', '229 €'))}),
     dict(kind='podcast', title=g(t('City at Night', 'Cidade à Noite', 'Ciudad de noche', 'La Ville la nuit', 'Stadt bei Nacht', 'Città di notte')), subtitle=g(t('Lights on the river', 'Luzes no rio', 'Luces en el río', 'Lumières sur le fleuve', 'Lichter am Fluss', 'Luci sul fiume')), image='nocturne', hours=50, url='https://audio.example/night', meta={'durationSeconds': 2520}),
     dict(kind='code', title='masonry.swift', body=CODE, tags=['swift'], hours=60, meta={'programmingLanguage': 'Swift'}),
     dict(kind='image', title=g(t('The Kiss', 'O Beijo', 'El beso', 'Le Baiser', 'Der Kuss', 'Il bacio')), subtitle='Gustav Klimt', image='kiss', tags=[g(ART)], hours=70, shelves=[5]),
     dict(kind='social', title='', subtitle='Ana Duarte', body=g(t('Saved for a rainy Sunday: one old film, one long read, one record from start to finish.', 'Guardado para um domingo de chuva: um filme antigo, uma leitura longa, um disco do começo ao fim.', 'Guardado para un domingo de lluvia: una película antigua, una lectura larga, un disco entero.', 'Gardé pour un dimanche de pluie : un vieux film, une longue lecture, un disque en entier.', 'Für einen Regensonntag: ein alter Film, ein langer Text, eine Platte von Anfang bis Ende.', 'Per una domenica di pioggia: un vecchio film, una lunga lettura, un disco dall’inizio alla fine.')), hours=80, url='https://social.example/ana/1', meta={'handle': '@anaduarte', 'network': 'Social'}),
     dict(kind='book', title='Frankenstein', subtitle='Mary Shelley', image='frankenstein', tags=[g(CLASSIC)], hours=95, shelves=[2], url='https://books.example/frankenstein', meta={'year': 1818, 'pageCount': 280}),
     dict(kind='image', title='Discomedusae', subtitle='Ernst Haeckel', image='jelly', tags=[g(SEA), g(ART)], hours=110, shelves=[1, 5]),
     dict(kind='article', title=g(t('Twelve seconds above the sand', 'Doze segundos acima da areia', 'Doce segundos sobre la arena', 'Douze secondes au-dessus du sable', 'Zwölf Sekunden über dem Sand', 'Dodici secondi sopra la sabbia')), site=g(t('Field Notes', 'Diário de Campo', 'Cuaderno de campo', 'Carnet de terrain', 'Feldnotizen', 'Appunti')), excerpt=g(t('The first flight was shorter than the wings of many planes today.', 'O primeiro voo foi mais curto que as asas de muitos aviões de hoje.', 'El primer vuelo fue más corto que las alas de muchos aviones de hoy.', 'Le premier vol fut plus court que les ailes de bien des avions actuels.', 'Der erste Flug war kürzer als die Spannweite vieler heutiger Flugzeuge.', 'Il primo volo fu più corto delle ali di molti aerei di oggi.')), image='flight', tags=[g(HISTORY)], hours=130, url='https://reading.example/flight', meta={'readingMinutes': 4}),
     dict(kind='music', title='Clair de lune', subtitle='Claude Debussy', image='lilies', tags=[g(CLASSIC)], hours=150, shelves=[1], url='https://music.example/clair-de-lune', meta={'year': 1905}),
     dict(kind='image', title='Earthrise', subtitle='NASA', image='earthrise', tags=[g(SPACE)], hours=170, shelves=[3]),
     dict(kind='image', title=g(t('Composition 8', 'Composição VIII', 'Composición VIII', 'Composition VIII', 'Komposition 8', 'Composizione VIII')), subtitle='Wassily Kandinsky', image='composition', tags=[g(ART)], hours=190, shelves=[5]),
    ]

def feeds(l):
    g = lambda d: d[l]
    return [
     dict(title=g(t('The Reading Room', 'Sala de Leitura', 'Sala de Lectura', 'La Salle de lecture', 'Der Lesesaal', 'Sala di lettura')), kind='articles', entries=[
       dict(title=g(t('How to look at one painting for an hour', 'Como olhar um quadro por uma hora', 'Cómo mirar un cuadro durante una hora', 'Regarder un tableau pendant une heure', 'Eine Stunde vor einem einzigen Gemälde', 'Come guardare un quadro per un’ora')), author='Marta Reis', excerpt=g(t('Sit down, pick a corner and wait. The picture changes.', 'Sente, escolha um canto e espere. O quadro muda.', 'Siéntate, elige una esquina y espera. El cuadro cambia.', 'Asseyez-vous, choisissez un coin et attendez. Le tableau change.', 'Setz dich, wähle eine Ecke und warte. Das Bild verändert sich.', 'Siediti, scegli un angolo e aspetta. Il quadro cambia.')), image='lilies', hours=1),
       dict(title=g(t('The wave that crossed the world', 'A onda que atravessou o mundo', 'La ola que cruzó el mundo', 'La vague qui a traversé le monde', 'Die Welle, die um die Welt ging', 'L’onda che attraversò il mondo')), author='Marta Reis', excerpt=g(t('A print made to be cheap became one of the best-known images there is.', 'Uma gravura feita para ser barata virou uma das imagens mais conhecidas que existem.', 'Un grabado hecho para ser barato se volvió una de las imágenes más conocidas.', 'Une estampe bon marché est devenue l’une des images les plus connues.', 'Ein billiger Druck wurde zu einem der bekanntesten Bilder überhaupt.', 'Una stampa economica è diventata una delle immagini più note.')), image='wave', hours=7)]),
     dict(title='Orbit Archive', kind='videos', entries=[
       dict(title=g(t('Earth rising over the Moon', 'A Terra nascendo sobre a Lua', 'La Tierra asomando sobre la Luna', 'La Terre se lève sur la Lune', 'Die Erde geht über dem Mond auf', 'La Terra che sorge sulla Luna')), image='earthrise', hours=3, seconds=912, video=True),
       dict(title=g(t('One photo of the whole planet', 'Uma foto do planeta inteiro', 'Una foto de todo el planeta', 'Une photo de la planète entière', 'Ein Foto vom ganzen Planeten', 'Una foto dell’intero pianeta')), image='earth', hours=27, seconds=754, video=True)]),
     dict(title=g(t('City at Night', 'Cidade à Noite', 'Ciudad de noche', 'La Ville la nuit', 'Stadt bei Nacht', 'Città di notte')), kind='podcast', entries=[
       dict(title=g(t('Lights on the river', 'Luzes no rio', 'Luces en el río', 'Lumières sur le fleuve', 'Lichter am Fluss', 'Luci sul fiume')), image='nocturne', hours=5, seconds=2520)]),
     dict(title=g(t('Field Notes', 'Diário de Campo', 'Cuaderno de campo', 'Carnet de terrain', 'Feldnotizen', 'Appunti')), kind='articles', entries=[
       dict(title=g(t('A chair in a few parts', 'Uma cadeira em poucas peças', 'Una silla en pocas piezas', 'Une chaise en quelques pièces', 'Ein Stuhl aus wenigen Teilen', 'Una sedia in pochi pezzi')), author='Leo Hart', excerpt=g(t('Steam, beech wood and a shape that never left.', 'Vapor, madeira de faia e uma forma que ficou.', 'Vapor, madera de haya y una forma que se quedó.', 'De la vapeur, du hêtre et une forme qui est restée.', 'Dampf, Buche und eine Form, die geblieben ist.', 'Vapore, faggio e una forma rimasta per sempre.')), image='chair', hours=11),
       dict(title=g(t('What jellyfish taught a draftsman', 'O que as águas-vivas ensinaram a um desenhista', 'Lo que las medusas enseñaron a un dibujante', 'Ce que les méduses ont appris à un dessinateur', 'Was Quallen einen Zeichner lehrten', 'Cosa le meduse insegnarono a un disegnatore')), author='Leo Hart', image='jelly', hours=30, read=True)]),
    ]

for l in L:
    json.dump(dict(reader=READER[l], shelves=[dict(name=n[l], symbol=s, **({'smart': dict(tags=[], text='', host='', onlyFavorites=False, onlyLater=False, **r)} if r else {})) for n, s, r in SHELVES], items=items(l), feeds=feeds(l)),
              open(f'{HERE}/{l}.json', 'w'), ensure_ascii=False, indent=1)
