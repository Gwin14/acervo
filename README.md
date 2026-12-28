# Acervo

Um lugar só para guardar músicas, livros, vídeos, filmes, jogos, produtos, leituras, imagens, código, posts, notas e links. Aplicativo nativo para iPhone, iPad e Mac, em Swift 6 e SwiftUI, sem nenhuma dependência de terceiros.

## Abrir e rodar

Precisa do Xcode 27 e roda em iOS 26, iPadOS 26 e macOS 26 ou mais novos.

1. Abra `Acervo.xcodeproj`.
2. Escolha o esquema **Acervo** e um destino (simulador, aparelho ou "My Mac").
3. Rode com ⌘R.

No simulador funciona direto. Para rodar em um aparelho ou sincronizar pelo iCloud, o Xcode precisa registrar estes identificadores na sua conta de desenvolvedor (ele oferece fazer isso em *Signing & Capabilities*):

| O quê | Identificador |
|---|---|
| App | `br.dev.fabiosantos.acervo` |
| Extensões | `.share`, `.widgets` e `.safari`, com o mesmo prefixo |
| Grupo de apps | `group.br.dev.fabiosantos.acervo` |
| Contêiner do iCloud | `iCloud.br.dev.fabiosantos.acervo` |

Antes de publicar na App Store, promova o esquema do CloudKit de *Development* para *Production* no CloudKit Console.

## Como está organizado

| Pasta | Conteúdo |
|---|---|
| `App/` | Telas, leitor, player, feeds, ajustes, onboarding e atalhos da Siri |
| `Packages/AcervoKit/Sources/AcervoKit` | Modelos, metadados, feeds, busca, importação, inteligência e sincronização |
| `Packages/AcervoKit/Sources/AcervoDesign` | Cores, formas, movimento e o desenho de cada objeto (disco, livro, fita, cartucho…) |
| `ShareExtension/` | Compartilhar de qualquer app |
| `SafariExtension/` | Botão do Safari |
| `Widgets/` | Widgets e controle da Central de Controle |

### O caminho de um link

1. A extensão, o atalho ou o app grava uma `Capture`. Nada espera pela rede.
2. `Library.save` cria o item na hora, com o tipo adivinhado pelo endereço.
3. `MetadataService` busca os dados: primeiro o serviço específico do site (`Providers.swift`), depois Open Graph, JSON-LD e o próprio HTML.
4. `KindResolver` confirma o tipo, a capa é baixada e as cores dela viram o ambiente da tela.
5. `Intelligence` escreve o resumo e as tags no aparelho, com Foundation Models. Sem Apple Intelligence, as tags vêm de análise de texto e o resumo fica de fora.

### Catálogos

`Catalog.swift` procura pelo nome, sem sair do app e sem chave de API: músicas, livros e podcasts na busca da Apple, filmes e artigos na Wikipédia, séries no TVmaze, jogos na Steam e código no GitHub. O resultado escolhido segue o caminho normal de um link, então chega com capa, dados e tipo. O que já está na biblioteca aparece carimbado com a data em que foi guardado.

### Transições no Mac

O `NavigationStack` do macOS troca de tela com um corte. `DeskStack.swift` cuida disso no lugar dele: o objeto sai da estante e voa até a página, volta para o mesmo lugar, e o gesto de dois dedos acompanha a mão. No iPhone e no iPad a navegação é a do sistema.

### Sincronização

`CloudSync` usa `CKSyncEngine` com o banco privado e o compartilhado. Cada coleção compartilhada vive em uma zona própria, para que o convite dê acesso só a ela. Tudo funciona sem conexão e sobe quando a rede volta.

## Testes

```bash
cd Packages/AcervoKit && swift test
```

Os testes usam uma pasta temporária e nunca tocam na sua biblioteca.

Dois ajustes ajudam no desenvolvimento, como variáveis de ambiente do esquema:

- `ACERVO_HOME=/algum/caminho` usa outra pasta para os dados e desliga o iCloud.
- `ACERVO_DEMO=1` enche uma biblioteca vazia com exemplos reais (só em Debug).

Para rever o onboarding, passe o argumento `-hasOnboarded NO`.
