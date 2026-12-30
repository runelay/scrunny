# Scrunny

[English](README.md) · **Português** · [Site](https://scrunny.runelay.com)

App nativo de captura para macOS 13+: aperta o atalho, seleciona a área, anota e copia já com moldura. Fica na barra de menus, sem ícone no Dock, e guarda tudo numa biblioteca.

## Recursos

<table>
<tr>
<td width="45%">
<h3>Selecionou, já está emoldurado</h3>
<p>Aperte o atalho e arraste sobre uma área. A imagem emoldurada vai para a área de transferência e aparece uma miniatura no canto, sem tirar o foco. É só colar.</p>
<p><a href="#depois-da-captura">Detalhes →</a></p>
</td>
<td><img src=".github/assets/features/capture.webp" alt="Seleção de uma área de um painel de exemplo, a miniatura com Copiado e a imagem colada num chat" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Aponte o que importa</h3>
<p>Seta, retângulo, elipse, caneta, marca-texto, texto e pixelar. As anotações continuam editáveis depois de fechar o editor.</p>
<p><a href="#editor">Detalhes →</a></p>
</td>
<td><img src=".github/assets/features/editor.webp" alt="Desenhando uma seta e um retângulo e pixelando dois e-mails" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Fundo do seu jeito</h3>
<p>Oito fundos prontos ou o seu, de cor, gradiente ou imagem. Margem e cantos mudam na hora.</p>
<p><a href="#editor">Detalhes →</a></p>
</td>
<td><img src=".github/assets/features/background.webp" alt="Trocando o fundo e mudando margem e cantos nos controles" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Pronto para o post</h3>
<p>Escolha o formato (16:9, 4:3, 1:1, 4:5, 9:16 ou <b>Carrossel X</b>) e posicione o print à vontade: arraste, mude o tamanho ou use um atalho como <b>Sangrar à direita</b> para empurrá-lo para fora da borda. Adicione suas figuras em PNG, como um logo, na frente ou atrás da janela, e mova, gire ou oculte cada uma. <b>Dividir para o X</b> corta a imagem em 2, 3 ou 4 fatias numeradas.</p>
<p><a href="#editor">Detalhes →</a></p>
</td>
<td><img src=".github/assets/features/post.webp" alt="Trocando o formato de 16:9 para 1:1, 4:5 e Carrossel X, arrastando o print para fora da borda direita e Dividir para o X mostrando três fatias numeradas" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Toda captura guardada</h3>
<p>Uma pasta por app, que abre em leque com as capturas mais recentes. Grade ou lista, busca com ⌘K.</p>
<p><a href="#biblioteca">Detalhes →</a></p>
</td>
<td><img src=".github/assets/features/library.webp" alt="Passando o mouse nas pastas, abrindo a pasta Safari e alternando grade e lista" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Organiza sozinho</h3>
<p>Cada captura vai para a pasta do app de origem e, nos navegadores, para a subpasta do site. <b>Organizar agora</b> arruma o resto, com prévia e desfazer.</p>
<p><a href="#organização-automática">Detalhes →</a></p>
</td>
<td><img src=".github/assets/features/organize.webp" alt="Organizar agora mostrando o plano e as novas pastas Safari, Finder e Terminal" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Limpe sem medo</h3>
<p>Apague uma seleção ou tudo que tem mais de 7 ou 30 dias. Vai para o Lixo do macOS, com <b>Desfazer</b>.</p>
<p><a href="#biblioteca">Detalhes →</a></p>
</td>
<td><img src=".github/assets/features/cleanup.webp" alt="Apagando duas capturas selecionadas, depois as com mais de 30 dias, e desfazendo" width="100%" /></td>
</tr>
</table>

<p><sub>Renderizado quadro a quadro a partir das próprias telas do app, com dados de exemplo. A área de trabalho, o painel e o chat em volta são simulações.</sub></p>

## Instalar

Pelo Terminal:

```bash
curl -fsSL scrunny.runelay.com/install | sh
```

Ou pelo DMG:

1. Baixe o [**Scrunny.dmg**](https://github.com/runelay/scrunny/releases/latest/download/Scrunny.dmg), abra e arraste o Scrunny para Aplicativos.
2. Abra o Scrunny. O macOS bloqueia a primeira abertura, porque o app é assinado com um certificado autoassinado, não com um Apple Developer ID, e não é notarizado.
   - **macOS 15 ou mais novo:** abra **Ajustes do Sistema → Privacidade e Segurança**, desça até o aviso sobre o Scrunny e clique em **Abrir Mesmo Assim**.
   - **macOS 13 e 14:** clique com o botão direito no Scrunny em Aplicativos, escolha **Abrir** e depois **Abrir** de novo.
   - **Ou no Terminal:** `xattr -dr com.apple.quarantine /Applications/Scrunny.app` tira a marca de download que faz o Gatekeeper checar o app.

As releases são assinadas com o certificado local do mantenedor, sempre o mesmo, então a permissão de Gravação de Tela continua depois de atualizar pela release. Um build próprio é assinado com o seu certificado, então trocar entre os dois pede a permissão de novo.

Ainda não há fórmula no Homebrew.

## Compilar

Precisa do Xcode ou das Command Line Tools (`xcode-select -p`) com o SDK do macOS 15 ou mais novo, e da identidade de assinatura **Scrunny Local** no chaveiro de login.

```bash
./scripts/create-signing-identity.sh
./build.sh
open /Applications/Scrunny.app
```

Para atualizar, saia do Scrunny antes e rode `./build.sh` de novo. `SKIP_INSTALL=1 ./build.sh` só monta `build/Scrunny.app`, e `./scripts/make-dmg.sh` gera o mesmo DMG publicado nas releases.

`create-signing-identity.sh` cria um certificado autoassinado no seu chaveiro de login, uma vez só, sem mexer em confiança do sistema. Na primeira assinatura o macOS pode pedir a senha do chaveiro para o `codesign`. Para remover: `security delete-identity -c "Scrunny Local"`.

O script compila com `swiftc` (arm64 + x86_64), monta `build/Scrunny.app`, assina com `Scrunny Local` e copia para `/Applications`. Sem a identidade ele para com erro em vez de assinar ad-hoc, porque com ad-hoc o macOS esquece a permissão de Gravação de Tela a cada build.

Conferir a assinatura: `codesign -d -r- /Applications/Scrunny.app`.

## Primeira execução

O app abre uma configuração guiada. Cada etapa se confere sozinha e avança:

1. **Início**: liga "Abrir na inicialização".
2. **Gravação de Tela**: "Permitir" coloca o Scrunny na lista e abre os Ajustes. Só a chave é manual. Se já ligou e não funcionou, "Redefinir e pedir de novo" apaga a permissão só do Scrunny (`tccutil reset ScreenCapture com.andersonbr.scrunny`).
3. **Atalho**: "Usar ⌘⇧4 no Scrunny" desliga só o ⌘⇧4 do macOS, guardando o valor anterior. Ou grave outro atalho.
4. **Teste**: uma captura de verdade pelo atalho, e a escolha do fundo padrão.
5. **Pronto**: abre a biblioteca.

Menu Scrunny → "Refazer configuração" repete tudo. Se algo quebrar depois, o app mostra só a etapa com problema. Em Ajustes (⌘,) ficam o fundo padrão, o atalho e "Devolver ⌘⇧4 ao macOS", que restaura o valor guardado e passa o Scrunny para ⌃⇧4.

O atalho padrão é `HotKeyConfig.standard` em `Sources/HotKey.swift`.

## Gravar um iPhone ou iPad por USB (Pro)

1. Conecte o aparelho ao Mac com um cabo USB de dados. Desbloqueie a tela e toque em **Confiar** se o aviso aparecer.
2. Pressione **⌘⇧6**, clique em **Dispositivo** e selecione o aparelho pelo nome. Se o macOS pedir acesso à câmera, permita para receber a imagem da tela pelo cabo.
3. Escolha se quer incluir a webcam, o microfone e o áudio do aparelho. O áudio do aparelho começa desligado. Clique em **Gravar** e mantenha a tela ligada e na mesma orientação.

O vídeo fica na biblioteca como um projeto editável. Com o **Zoom automático** ligado, o Scrunny analisa as mudanças na imagem no próprio Mac e aproxima as áreas de interesse. A gravação USB não traz as posições dos toques. Você pode mover, redimensionar ou remover cada zoom na linha do tempo. Para aplicar o recurso a um projeto antigo, abra o painel **Zoom** no editor e ligue **Zoom automático**. Os zooms manuais são preservados.

Nas novas gravações de iPhone, a opção **Moldura do iPhone** já vem ligada no painel **Moldura** do editor. Se você recortar a tela, a moldura fica oculta até remover o recorte.

## Depois da captura

A imagem emoldurada já vai para a área de transferência e aparece uma miniatura no canto inferior direito, sem tirar o foco do app em que você está. Dela dá para salvar, editar, fechar ou arrastar. Some em 6 s ou ao clicar fora. Em Ajustes dá para voltar a abrir o editor direto, ou copiar sem a moldura.

## Organização automática

Cada captura vai para a pasta do app de origem. Nos navegadores, para a subpasta do site, deduzido do título da janela. Regras em Ajustes ("título contém", "app") vêm primeiro. O que você moveu à mão não é mexido. "Organizar agora" arruma o que está em Sem pasta, com prévia e desfazer.

## Onde ficam as capturas

O Scrunny salva os prints automaticamente em `~/Scrunny Projects/Pictures` e as gravações editáveis em `~/Scrunny Projects/Models`. Os MP4, GIFs e cópias de projetos `.scrunny` exportados vão para `~/Scrunny Projects/Videos`. Na primeira abertura depois da atualização, o app move a biblioteca que você já tem, inclusive a de `~/Pictures/Scrunny`, para essas pastas.

```
~/Scrunny Projects/
  Pictures/                              prints
    Página inicial.scrunny/              pacote do print
      original.png                       intocado
      .meta.json                         anotações, fundo, margem, cantos, data, app de origem
      .thumb-2.jpg                       miniatura emoldurada (640 px)
    Trabalho/                            pasta sua (até 2 níveis)
      .scrunny-folder                    cor e app da pasta
      Captura ….scrunny/
  Models/                                gravações editáveis, com as mesmas pastas (até 2 níveis)
    Demonstração.scrunnyrec/             pacote da gravação editável
      screen.mp4                         gravação original
      project.json                       edições, quando houver
  Videos/                                exportações
    Demonstração.mp4                     vídeo ou GIF exportado
    Demonstração.scrunny                 cópia do projeto
  .scrunny/                              settings.json, backgrounds/, incoming/
```

A imagem emoldurada é gerada na hora de copiar, salvar ou arrastar. Sem `.meta.json`, ou com ele corrompido, a captura continua na biblioteca com o fundo padrão.

No editor de vídeo, **Salvar projeto** (⌘S) grava as edições imediatamente na biblioteca. O salvamento automático continua ativo. Para retomar a edição, abra a gravação na biblioteca.

Abra **Exportados** na biblioteca para buscar pelo nome, reproduzir um vídeo ou GIF na Visualização Rápida, mostrar o arquivo no Finder ou enviá-lo para o Lixo. **Desfazer** recupera a exportação. O projeto editável continua em Models. A lista inclui os MP4 e GIFs salvos diretamente em Videos e as novas exportações que o Scrunny salvar em outras pastas.

Em **Ajustes → Gravação → Pasta de exportação**, você escolhe o destino padrão dos vídeos e GIFs exportados e das cópias de projetos. O padrão é `~/Scrunny Projects/Videos`. Mudar esse destino mantém a biblioteca no mesmo lugar.

**Exportar uma cópia do projeto…** gera um arquivo editável `.scrunny`. Nos prints, a mesma extensão identifica um pacote. A cópia do projeto inclui a gravação original, até o que você cortou, cobriu ou desfocou. Para compartilhar só o resultado editado, exporte em MP4 ou GIF e revise o vídeo antes de enviar.

## Biblioteca

- ⌘K busca por nome, pasta, data, app ou texto dentro dos prints. Dá para digitar várias palavras e omitir os acentos.
- Grade ou lista no topo de Prints. Botão direito na pasta muda cor, nome ou apaga.
- Clique, ⌘-clique, ⇧-clique e ⌘A selecionam. Duplo clique ou Enter abre o editor.
- Arraste para uma pasta da barra lateral para mover, ou para outro app para soltar a imagem emoldurada.
- Delete apaga a seleção. "Limpar" apaga por idade, pasta ou tudo. Nada é apagado de vez: vai para o Lixo do macOS, com "Desfazer" (ou ⌘Z).
- "Mudar fundo" vale para uma ou várias. Dá para criar fundo de cor, gradiente ou imagem.

## Editor

- Selecionar (V), seta (A), retângulo (R), elipse (O), caneta (P), marca-texto (H), texto (T), pixelar (B). Shift trava a seta em 45° e deixa formas quadradas.
- Posição (M): arraste o print ou uma figura, role ou pince para escalar, ⌥ + rolagem ou o gesto de girar gira a figura, duplo clique volta ao centro.
- Formato, Figuras e Dividir para o X ficam na barra de baixo. Figuras começa vazia: "Adicionar figura" guarda um PNG ou JPEG seu para as próximas capturas. O X só junta as fatias se você anexar na ordem 1, 2, 3…
- 1 a 6 escolhem a cor, [ e ] afinam ou engrossam o traço.
- ⌘T texturas, ⌘N criar fundo, ⌘D fundo padrão, ⌘F formato, ⌘G figuras, ⌘E dividir para o X.
- ⌘Z / ⌘⇧Z, Delete apaga a anotação ou figura selecionada.
- ⌘C copia e fecha, ⇧⌘C copia a imagem e as notas numeradas para um agente de IA, ⌘S salva na Mesa, a mão arrasta para outro app, o alfinete torna o fundo atual o padrão, Esc fecha. As edições voltam para a biblioteca ao copiar, salvar e fechar.

## Barra de menus e aparência

O Scrunny fica na barra de menus, sem ícone no Dock. Ele aparece no Dock e no ⌘Tab só enquanto a biblioteca, um editor, os Ajustes, a configuração ou "Sobre o Scrunny" estão abertos, e volta para a barra de menus quando você fecha o último. A miniatura depois da captura nunca o leva ao Dock. Em Ajustes, "Mostrar no Dock" deixa o ícone lá o tempo todo. Ao abrir no login ele não mostra nada.

O menu do ícone tem "Capturar área", "Abrir biblioteca", "Ajustes…", "Sobre o Scrunny", "Procurar atualizações…" e "Sair".

Em Ajustes → Aparência: "Sistema" (padrão), "Claro" ou "Escuro", aplicado na hora em todas as janelas. O fundo das capturas e as imagens copiadas ou salvas nunca mudam com o tema.

## Atualizações

No máximo uma vez por dia o Scrunny pergunta à API pública do GitHub qual é a release mais nova (`api.github.com/repos/runelay/scrunny/releases/latest`). Se houver uma mais nova, o menu da barra mostra "Atualizar para 0.x.y", e Ajustes e "Sobre o Scrunny" mostram as notas da versão com o botão "Atualizar".

"Atualizar" baixa o `Scrunny.dmg` da release e confere antes de instalar: assinatura válida (`codesign --verify --strict --deep`), o mesmo identificador do app, a versão da release e a assinatura do mesmo certificado do app aberto. Se algo não bate, para e diz o motivo. Depois manda a versão antiga para o Lixo, coloca a nova em `/Applications` e reabre. Editores abertos são salvos antes.

## 🤖 Agentes (MCP)

Claude Code, Codex, Cursor e qualquer outro cliente MCP podem tirar, achar, ler, nomear e organizar as suas capturas. O agente roda `Scrunny --mcp`, uma ponte pequena que fala com o app aberto por um socket local (`~/Scrunny Projects/.scrunny/agent.sock`, que só o seu usuário lê). Assim a captura usa a permissão de Gravação de Tela do app e a biblioteca atualiza na hora. Se o Scrunny estiver fechado, a ponte abre ele em segundo plano.

**Configurar.** Em **Ajustes → Agentes**, clique em **Conectar ao Claude Code**, ou rode:

```bash
claude mcp add scrunny -- /Applications/Scrunny.app/Contents/MacOS/Scrunny --mcp
```

Para Cursor, Codex e outros clientes que usam configuração em JSON:

```json
{
  "mcpServers": {
    "scrunny": {
      "command": "/Applications/Scrunny.app/Contents/MacOS/Scrunny",
      "args": ["--mcp"]
    }
  }
}
```

**Ferramentas.**

| Ferramenta | O que faz |
|---|---|
| `take_screenshot` | Captura a tela, a janela de um app, uma região ou uma seleção feita por você; guarda na biblioteca e devolve a imagem |
| `list_screenshots` | Lista por pasta, app, data ou nome, das mais novas para as mais antigas |
| `search_screenshots` | Acha capturas pelo texto que aparece nelas (OCR no Mac, português e inglês) e pelo nome |
| `get_screenshot` | Metadados, texto do OCR e a imagem, original ou com moldura |
| `rename_screenshot` | Dá um nome descritivo à captura |
| `move_screenshots` | Move capturas para uma pasta como `Safari/Design`, criada se faltar |
| `list_folders` · `create_folder` | A árvore de pastas com contagens, e pastas novas |
| `delete_screenshots` | Manda capturas para o Lixo do macOS |
| `organize_library` | Organiza as capturas sem pasta por app e site |
| `copy_screenshot` | Copia uma captura para a área de transferência |
| `list_recording_targets` | Telas e janelas que dá para gravar |
| `start_recording` · `stop_recording` | Grava uma tela, janela ou área (Pro), com `duration_seconds` opcional para parar sozinho, e salva o vídeo na biblioteca |
| `recording_status` | Se há gravação em andamento e há quantos segundos |
| `get_recording` | Lê a edição de uma gravação (trim, cortes, velocidade, zoom, proporção, legendas, export) e a transcrição (Pro) |
| `edit_recording` | Muda a edição: trim, corte, aceleração, zoom, proporção, fundo, legendas, ajustes de export (Pro) |
| `get_recording_frame` | Assiste a gravação em quadros: um momento, vários, ou quadros espalhados pelo vídeo inteiro (Pro) |
| `pause_recording` · `resume_recording` | Pausa e retoma a gravação em andamento |
| `open_recording` | Abre a gravação no editor de vídeo (Pro) |
| `export_recording` | Renderiza a gravação editada em mp4 ou gif (Pro) |

**Exemplos de pedido.**

- "Tira um print da janela do Safari e me diz o que está errado no layout."
- "Acha o print com a mensagem de erro de ontem e me explica."
- "Renomeia os prints de hoje descrevendo o que tem neles e move os do Figma para Design/Mockups."
- "Captura o simulador e copia com moldura para eu colar no PR."

Depois de cada captura, o Scrunny usa o Vision da Apple para ler o texto no Mac e o salva como `text` no `.meta.json`. Os prints antigos entram no índice de busca local em segundo plano. Os resultados são atualizados conforme os prints ficam disponíveis na busca. Capturas feitas por um agente ficam marcadas com `"origin": "agent"` na origem.

## Privacidade

- A única conexão de rede é a procura por atualizações: um GET na API pública do GitHub, no máximo uma vez por dia, com o user agent `Scrunny/<versão>` e sem cookies. Não envia capturas, nomes de arquivo nem dados pessoais, só o que qualquer requisição HTTPS leva (o seu IP). Desligue em Ajustes → "Procurar atualizações automaticamente"; "Procurar agora" continua procurando quando você clica. O download só acontece ao clicar em "Atualizar".
- Sem conta e sem telemetria. Se o Scrunny fechar sozinho, ele mostra o relatório na próxima abertura e só envia se você clicar em **Enviar**. Capturas e gravações nunca vão junto.
- Os [agentes (MCP)](#-agentes-mcp) falam com o app só por um socket local, que só o seu usuário lê, e não fazem nenhuma requisição de rede. Depois de conectado, um agente consegue capturar a tela sem pedir a cada vez, então conecte só agentes em que você confia.
- O reconhecimento de texto (OCR) roda no Mac, com o Vision da Apple.
- O Scrunny pede Gravação de Tela para capturar o Mac, Câmera para a webcam ou a tela de um iPhone ou iPad via USB e Microfone para gravar sua voz. O macOS pode pedir acesso à Mesa quando o Scrunny salva lá.
- O Scrunny salva o app de origem e o título da janela no `.meta.json` para organizar as capturas. O índice de busca local também guarda o nome e o identificador do app e o texto reconhecido. Antes de compartilhar uma pasta `.scrunny`, confira se o título ou o texto contêm informações privadas.
