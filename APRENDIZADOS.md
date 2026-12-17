# Aprendizados — SouPMRR

Registro dos erros que já custaram caro neste projeto e do que fazer para não
repeti-los. Cada item nasceu de um problema real, não de boa prática genérica.

Quem chegar aqui depois: **leia antes de publicar uma versão.** A maioria destes
itens só aparece em produção, quando o custo de errar é uma semana de fila.

---

## 1. O simulador iOS não roda release — teste em aparelho físico

**O que aconteceu.** A versão 2.1.0 foi rejeitada pela Apple por fechamento
inesperado na abertura (*Performance: App Completeness*). Não havia crash log
em lugar nenhum da App Store Connect, e a TestFlight mostrava aquele build com
**zero instalações e zero sessões** — ele foi do upload direto para a revisão,
sem nunca ter rodado num iPhone de verdade.

**Por quê.** O simulador recusa release e profile mode (`Releasemode is not
supported by iPhone 17`); só executa debug. Tudo que só quebra em release passa
despercebido em qualquer teste local.

**O que fazer.** Depois de `flutter build ipa`, subir pelo Organizer do Xcode,
instalar pela TestFlight num iPhone físico e **abrir o app**. Só então enviar
para revisão. Uma rejeição custa cerca de uma semana; o teste custa dez minutos.

---

## 2. Desenhe a tela antes de inicializar serviços

**O que aconteceu.** Causa provável do crash acima. O `main()` tinha cerca de
dez `await` sem proteção — Firebase, notificações, permissões — e o `runApp()`
era a última linha. Se qualquer um travasse ou demorasse, o app não desenhava
nada, e o *watchdog* do iOS mata processo que não produz o primeiro frame a
tempo (`0x8badf00d`).

**O que fazer.** `runApp()` primeiro. Inicialização pesada vai depois, fora do
caminho crítico, com tempo limite e isolada em `try/catch` por serviço — uma
falha de um não pode impedir o app de abrir. Nenhum diálogo de permissão do
sistema durante a abertura.

---

## 3. Nunca escreva chave de API no código — este repositório é público

**O que aconteceu.** A chave da API de legislações ficou versionada em texto
claro em `lib/utils/api_services.dart` (entrou em `3522d09`).

**O que importa entender.** Remover a chave do arquivo **não desfaz a
exposição**: ela continua no histórico do Git, público, para sempre. A única
correção real é **rotacionar a chave no servidor**. Tirar do código impede a
próxima exposição, não apaga a anterior.

**Limite da solução atual.** Hoje a chave vem do build
(`--dart-define-from-file=env.json`, com `env.json` fora do Git). Isso resolve
"qualquer pessoa lê no GitHub", mas **não torna a chave secreta para quem
instala o app** — chave compilada em binário é extraível. A correção definitiva
é a API de legislações ser chamada pelo nosso backend, que já autentica o
militar, em vez de pelo aplicativo.

---

## 4. `minSdk` dinâmico muda sozinho

**O que aconteceu.** Um commit trocou o valor literal por
`minSdk = flutter.minSdkVersion`. Numa atualização do Flutter, isso subiu de 21
para 24 sem ninguém decidir, e a Play Store avisou que **1.732 aparelhos**
tinham deixado de ser compatíveis.

**O que fazer.** `minSdk` fica com valor literal e comentário explicando por que
é aquele número. Hoje está travado em 24 porque `local_auth_android` exige — não
dá para voltar a 21.

---

## 5. `ORDER BY ... DESC` no Postgres traz `NULL` primeiro

**O que aconteceu.** O cron que avisa sobre contracheque novo lia o mês mais
recente da base e imprimia `Mês mais recente na base: /0 (0)`. A view tinha sete
linhas com `ano`/`mes` nulos, e no Postgres `NULL` vem antes em ordem
decrescente. O cron teria rodado para sempre sem nunca notificar ninguém, em
silêncio.

**O que fazer.** Filtrar `WHERE ano IS NOT NULL AND mes IS NOT NULL`, ou usar
`NULLS LAST`. E desconfiar de resultado vazio que não acusa erro.

---

## 6. Modo de simulação tem que ser realmente read-only

**O que aconteceu.** O `--simular` do mesmo cron gravava no banco: a rotina que
populava os registros rodava **antes** da checagem do modo simulação.

**O que fazer.** A checagem vem primeiro, antes de qualquer escrita. "Simular"
que escreve é pior que não ter simulação, porque dá falsa confiança.

---

## 7. Descrição da loja só pode citar o que abre de verdade

**O que aconteceu.** Ao reescrever a página da App Store, a descrição listava
escalas de serviço, SVI e consulta de patrimônio. Os três estão no código —
rotas registradas, telas existentes — mas **escalas e SVI estão bloqueados**
(`grid_menu.dart`, conjunto `_emDesenvolvimento`, mostram "Em breve" e não
abrem) e a tela de patrimônio está órfã, sem nada que navegue até ela.

**O que fazer.** Antes de escrever texto de loja, conferir o que o usuário
realmente alcança tocando na interface — a existência da rota não prova nada.
Descrição que promete recurso indisponível é motivo recorrente de rejeição.

---

## 8. Conformidade de criptografia trava o build em silêncio

**O que aconteceu.** Depois do upload da 2.1.2, a compilação não aparecia para
seleção. Não era demora de processamento: estava parada em *"Faltam dados de
conformidade"*, esperando a resposta sobre exportação de criptografia.

**O que fazer.** Já resolvido na raiz — o `Info.plist` declara
`ITSAppUsesNonExemptEncryption = false` (o app só consome o TLS do sistema, o
que cai na isenção). A App Store Connect não pergunta mais.

---

## 9. Detalhes de UI que já geraram retrabalho

- **`InputDecorator` esconde `prefixText`/`suffixText`** enquanto o campo está
  vazio e sem foco. Três campos de duração apareciam só como "0". Rótulo que
  precisa estar sempre visível vai fora da caixa.
- **`withValues(alpha:)` substitui o alfa, não multiplica.** Aplicar sobre uma
  cor que já era translúcida deixa o elemento mais opaco, não mais discreto.
- **`ShaderMask` com `BlendMode.srcATop` e cores transparentes apaga o
  conteúdo.** Para brilho sobre texto, usar cores opacas.
- **Ícone adaptativo Android:** a camada tem 108dp, mas o sistema só garante os
  72dp centrais e ainda aplica zoom. Arte ocupando a camada inteira sai
  esticada. Sem `mipmap-anydpi-v26/ic_launcher.xml`, o Android 8+ aplica o
  tratamento legado e desenha a borda clara em volta.

---

## 10. Não monte o `future:` dentro do `build()`

**O que aconteceu.** A tela do contracheque piscava ao tocar em compartilhar e
piscava de novo ao cancelar a folha do sistema. A causa não era o
compartilhamento: o `FutureBuilder` recebia `future: _buscaDadosSql()`, montado
dentro do `build()`. Cada `setState` criava uma consulta nova, o FutureBuilder
voltava para `ConnectionState.waiting` e a tela inteira virava indicador de
carregamento. Os dois `setState` do fluxo davam as duas piscadas.

O mesmo padrão estava em mais dois lugares. No card de tempo de serviço era
pior: ele era `StatelessWidget` e o `build` observa o Auth com `listen: true`,
então **toda notificação do Auth disparava uma requisição HTTP nova**.

**O que fazer.** O Future vai num campo do State, criado uma vez e refeito só
quando alguma entrada dele muda. Se a entrada muda (como o ano selecionado),
recrie no `setState` que a altera.

**Como medir.** Contar as execuções no log em vez de tentar flagrar a piscada
numa captura. Se abrir a folha e cancelar mantém a contagem parada, acabou.

---

## 11. Toda página precisa pintar o próprio fundo

**O que aconteceu.** Na navegação dava para ver a tela de saída **através** da
tela de entrada, com os dois conteúdos legíveis ao mesmo tempo. Parecia
navegação rápida demais ou falha de renderização.

**Por quê.** O fundo do app era pintado uma vez só, atrás do Navigator, e o
tema define `scaffoldBackgroundColor: Colors.transparent`. Ou seja, **toda**
Scaffold do app é translúcida por padrão — não apenas as que declaram isso
explicitamente. Durante o push, a rota que entra deixa ver a que sai.

**O que fazer.** Toda página retorna `FundoSuave(child: Scaffold(...))`, como a
home sempre fez. O `FundoSuave` é opaco, então o visual não muda e a rota passa
a ser opaca. Página nova no app: envolva, ou o defeito volta.

**Como medir.** `timeDilation = 25.0` (importando com
`show timeDilation`, senão colide com o `Priority` do flutter_local_notifications)
e capturar o meio da transição. Antes: dois conteúdos sobrepostos. Depois:
borda nítida entre as telas.

---

## 12. Confirme a causa antes de culpar a tela

**O que aconteceu.** Numa captura, a Ficha Individual apareceu em tema claro e
eu concluí que a tela estava fora do padrão. Ao verificar, a barra inferior e a
barra de status também estavam claras: era o app inteiro em tema claro naquele
instante, não aquela tela. O arquivo não tem nenhuma cor clara fixa e já usa
`CartaoVidro` e `theme.brightness`.

**O que fazer.** Antes de redesenhar uma tela por "estar fora do padrão",
conferir se o desvio é dela ou do app todo — olhar as barras do sistema, a
configuração de tema e tentar reproduzir. Não foi possível reproduzir aquele
render, e a tela ficou como estava.

---

## 13. No dart_pdf, cor com alfa é pintada cheia

**O que aconteceu.** No redesenho do contracheque em PDF usei cores
translúcidas para os fios, as faixas alternadas e as etiquetas P/D. Saiu tudo
chapado: as linhas pares viraram azul sólido com o texto ilegível, as
etiquetas viraram blocos sem a letra, e o cartão do líquido saiu branco com o
valor branco por cima — invisível.

**Por quê.** O `setFillColor` do pacote emite apenas `r g b rg`. O canal alfa
do `PdfColor` é descartado no preenchimento; não existe nenhuma referência a
`.alpha` no arquivo de gráficos.

**O que fazer.** Pré-misturar a cor contra o fundo real
(`mistura(fundo, frente, t)`). Transparência de verdade só com `pw.Opacity`,
que é o que a marca d'água do brasão usa. Pré-misturar ainda imprime melhor,
porque não depende de grupo de transparência do leitor de PDF.

---

## 14. No dart_pdf, só SpanningWidget quebra entre páginas

**O que aconteceu.** Depois de trocar o encolhimento de fonte por paginação de
verdade, um contracheque de 42 rubricas estourava em
`TooManyPagesException` e o usuário via "Não foi possível gerar o PDF".

**Por quê.** No `MultiPage`, apenas widgets que implementam `SpanningWidget`
— `Table`, `Column`/`Row`, `Wrap`, `GridView`, `Text` — se dividem entre
páginas. Eu tinha envolvido a tabela num `Padding` e num `ClipRRect` para dar
a calha lateral e arredondar os cantos. Qualquer embrulho desses trava a
quebra, e o MultiPage fica gerando páginas até bater no limite de 20.

**O que fazer.** A tabela entra como filha direta do `build:`. A calha lateral
vem da `margin` do `PageTheme`, e o arredondamento vem do `borderRadius` na
decoração da própria linha de cabeçalho.

**Efeito colateral a lembrar.** Quando o PDF passa a ter mais de uma página, a
rasterização para imagem precisa percorrer todas e empilhá-las. Pedir
`pages: [0]` estava certo enquanto o documento sempre cabia numa página; depois
da paginação, faria a imagem perder rubricas sem avisar.

---

## 15. PlistBuddy apaga os comentários do Info.plist

**O que aconteceu.** Ao subir a versão com
`PlistBuddy -c "Set :CFBundleShortVersionString ..."`, o arquivo foi reescrito
inteiro: as chaves saíram reordenadas em ordem alfabética e o comentário que
explicava a chave `ITSAppUsesNonExemptEncryption` desapareceu. Nenhum valor se
perdeu, mas o comentário era justamente o que impedia alguém remover a chave
sem saber por que ela estava ali.

**O que fazer.** Para mexer no Info.plist, editar o XML direto. Se usar o
PlistBuddy por conveniência, conferir o diff depois — `git diff` denuncia na
hora, pela quantidade de linhas alteradas muito maior que a mudança pedida.

---

## 16. O aviso de UIScene no build era a causa de duas rejeições

**O que aconteceu.** A Apple rejeitou a 2.1.0 e a 2.1.2 com "crashed on launch".
Na primeira rejeição não havia crash log nem aparelho informado, e eu atribuí ao
watchdog do iOS — reestruturei o `main()` para desenhar antes de inicializar.
Não resolveu, porque não era isso.

Na segunda rejeição a Apple anexou os logs. O frame 0 da thread principal:

    UIKitCore  __UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption_block_invoke
    EXC_BREAKPOINT / SIGTRAP · iPad15,3 · iPadOS 27.2

O iPadOS 27.2 derruba na abertura os apps que não adotaram o ciclo de vida
`UIScene`. O UIKit dispara a armadilha **antes de qualquer código nosso rodar** —
nem Dart, nem plugin, nem `main()`. Por isso a reestruturação não alcançava.

**Por que só no iPad.** No iPhone a adoção ainda era apenas um aviso. Os testes
pela TestFlight em iPhone passavam, e isso reforçou a hipótese errada.

**O que eu deveria ter visto.** O `flutter run` imprimia, em todos os builds:

    To ensure your app continues to launch on upcoming iOS versions,
    UIScene lifecycle support will soon be required.

Eu tratei como mais um aviso de depreciação, junto dos de Kotlin e Swift Package
Manager. Era a causa raiz, em texto claro, na saída de todo build.

**A correção.** `UIApplicationSceneManifest` no Info.plist apontando para o
`FlutterSceneDelegate`, que o engine já fornece. Uma janela só, então
`UIApplicationSupportsMultipleScenes` fica falso.

**O que fazer daqui em diante.**

- Ler os avisos de depreciação do build, não só os erros. "Will soon be
  required" tem data de validade, e ela chega sem avisar de novo.
- Rejeição por crash sem log: pedir o log à Apple antes de teorizar. Duas
  semanas de fila se perderam numa hipótese que os logs teriam derrubado em
  minutos.
- Testar em iPad, não só em iPhone. A Apple revisa no aparelho que quiser, e
  escolheu iPad nas duas vezes.


---

## 17. Link de uso único: reabrir o e-mail não pode parecer erro

**O que aconteceu.** Um militar relatou "Link inválido ou expirado" ao confirmar
o e-mail. O log de acesso do servidor mostrou que ele **confirmou no primeiro
clique** e depois reabriu o mesmo e-mail oito vezes. Como o token é apagado na
confirmação, todas as aberturas seguintes caíam na página de erro. Ele ainda
pediu mais cinco links, e cada pedido invalida o anterior, então abriu um link
que já tinha sido substituído.

**O que não era.** A primeira suspeita foi fuso horário (quem cria o link não
ajusta o fuso da conexão; quem valida, sim). Uma consulta ao tipo da coluna
derrubou a hipótese: `timestamp without time zone` com os dois lados no mesmo
fuso. Conferir antes de corrigir economizou uma mudança desnecessária.

**A correção.** O `confirm_email.php`, quando não acha o token mas o cadastro já
está verificado com o mesmo endereço, mostra uma página **informativa** (ícone
azul): "Seu e-mail já foi confirmado". O erro vermelho ficou só para quando o
e-mail realmente não foi confirmado, com o texto avisando que um envio mais
recente substitui o anterior.

**O que fazer daqui em diante.**

- Antes de mexer em código por relato de usuário, olhar o **log de acesso**: ele
  mostra a sequência real de cliques e quem abriu primeiro (pessoa ou robô).
- O robô **Google-Read-Aloud** aparece abrindo links de e-mail. Hoje chegou
  depois da pessoa, mas se chegar antes, gasta o link sozinho. Se voltar a
  acontecer, a saída é a página do link pedir um clique de confirmação (POST).

---

## 18. Deploy na API: backup fora da pasta pública, envio com lftp, conferir

**O que aconteceu.** Um envio por FTP com `curl -T` falhou no meio e deixou o
`confirm_email.php` de produção com **0 bytes**. A página ficou em branco por
cerca de dois minutos, até o reenvio. Além disso, o primeiro backup foi feito
como `.bak` dentro da pasta pública, onde qualquer um baixaria o código-fonte.

**O que fazer, sempre, nesta ordem.**

1. Baixar o arquivo do servidor e comparar com a cópia local (`cmp`): se alguém
   mexeu direto no servidor, não sobrescrever às cegas.
2. Backup na pasta de backups **fora** da pasta pública.
3. Enviar com `lftp` (`set ftp:ssl-force true; put ...`), nunca `curl -T`.
4. Baixar de novo e `cmp` com o local; depois um teste HTTP que não envie e-mail
   nem grave nada.
5. Arquivo novo que outro inclui (`require_once`) sobe **antes** de quem o inclui.

**Comparar o servidor inteiro traz as credenciais junto (27/10/2026).** O
passo 1 é um arquivo por vez, e assim é seguro. Espelhar a pasta publicada
para conferir tudo de uma vez é tentador e **baixa os arquivos de
credencial** — no nosso caso o `conexao.php`, com a senha do banco; no painel,
o `nucleo/local.php`, com o segredo dos links assinados. O `.gitignore`
protege o repositório, **não** protege uma pasta temporária, um scratchpad nem
a área de transferência, e lá eles ficam esquecidos. Aconteceu assim: a sessão
do painel espelhou a pasta inteira para comparar com o repositório e
percebeu depois, ao responder uma pergunta sobre onde o segredo morava.

**O que fazer:** comparar por lista de nomes (`cmp` arquivo a arquivo, como o
passo 1), e não por espelho. Se espelhar for inevitável, apagar o espelho no
fim e conferir que nenhum arquivo de credencial sobrou. Conferência boa: o
`git ls-files` do repositório da API não devolve `conexao.php`,
`conexaoHomologacao.php` nem `error_log` — se devolver, a credencial entrou no
git e removê-la do HEAD não basta (§3).

---

## 19. API PHP se testa localmente antes de subir

**O que aconteceu.** O fluxo "Não lembro minha senha atual" mexeu no
`recuperar_senha.php`, que atende a tela de login de todo mundo. Subir sem
testar seria testar em produção.

**Como foi testado.** PostgreSQL local (Homebrew) com as mesmas tabelas e
colunas usadas pela API, `php -S` servindo uma cópia da pasta da API, e o
PHPMailer trocado por um stub que grava o e-mail em arquivo (assim dá para ler o
código de 6 dígitos sem enviar nada). O app rodou no simulador apontando **só**
esse endpoint para o servidor local, por um `--dart-define` temporário, removido
depois do teste.

**O que o teste pegou.** Depois de um código errado o campo continuava cheio, e
redigitar exigia apagar os seis dígitos. Agora ele limpa sozinho.

**Detalhes que custaram tempo.** O PostgreSQL recusa socket em caminho com mais
de 103 bytes (usar TCP em 127.0.0.1) e precisa de `LC_ALL=en_US.UTF-8` para
subir no macOS.

---

## 20. "Já confirmado" precisa provar que é o dado novo

**O que aconteceu.** A tela de e-mail decidia que a confirmação tinha chegado
quando o servidor respondia `verificado = true` e `aguardando = false`. Para
quem já tinha e-mail verificado e pedia a troca, isso também acontecia sem
clique nenhum: bastava o link de 15 minutos vencer. A tela diria "E-mail
confirmado!" com o endereço antigo ainda no cadastro.

**A correção.** Além dos dois sinais, o e-mail que o servidor devolve (mascarado)
tem que ser o novo. Sem isso, a tela continua aguardando.

**O que fazer daqui em diante.** Quando a tela espera um estado mudar, conferir
se esse estado não podia **já** ser verdadeiro antes da ação do usuário. Se
podia, comparar o próprio dado que muda (aqui, o endereço), não só uma flag.

---

## 21. Regra de segurança tem que valer em todas as portas de entrada

**O que aconteceu.** O Primeiro acesso já recusava e-mail de teste e e-mail de
outra matrícula. A tela "Meu e-mail" usava outro endpoint, que só conferia o
formato: `teste@gmail.com` passou e o link de confirmação foi parar na caixa de
um desconhecido. Se ele clicasse, a recuperação de senha do militar passaria a
ser dele.

**A correção.** As regras foram para um arquivo comum da API
(`validacao_email.php`), usado antes de enviar o link e de novo na confirmação:
e-mail de teste ou descartável, domínio digitado errado, domínio sem servidor de
e-mail, o próprio e-mail já verificado e e-mail que pertence a outra matrícula.
Na confirmação, a checagem se repete porque, entre o envio e o clique, outro
militar pode ter confirmado o mesmo endereço. Links antigos para e-mail de teste
também passaram a ser recusados.

**O que fazer daqui em diante.** Antes de criar ou mexer num caminho que grava
um dado sensível (e-mail, senha, telefone), procurar **todos** os outros pontos
da API que gravam o mesmo dado e conferir se seguem as mesmas regras. A regra
nova fica no arquivo comum, nunca copiada para um só endpoint.

---

## 22. Certidões: o módulo antigo falhava em silêncio havia dois meses

**O que aconteceu.** A tela de Certidões pedia a certidão e esperava duas
aprovações (chefia e DRH). O `error_log` da pasta `certidoes/` da API tinha
**2.577 linhas** desde agosto com `relation "recursoshumanos.solicitacao_certidao"
does not exist`: a tabela só existia no banco da intranet. Ninguém conseguia
pedir certidão pelo app, e a tela só mostrava "erro".

**A substituição (16/10/2026).** Autoemissão, porta fiel da intranet (branch
`feature/sigrh-modulo`): Tempo de Serviço, Vínculo Funcional e Ficha Funcional,
com a mesma Declaração de Conferência (v2), o mesmo layout TCPDF, o QR Code e a
validade de 30 dias. O PDF é gerado no servidor e entregue na hora.

- **API:** `sigrh/certidoes/autoemissao.php` (painel e emitir, sempre com
  matrícula + MD5 da senha), `verificar.php` (página pública do QR) e as
  bibliotecas `certidao_lib.php`, `certidao_dados.php` (somente leitura) e
  `certidao_pdf.php`. O TCPDF fica em `~/private/vendor/tcpdf`, fora da pasta
  pública.
- **Banco:** `public.soupm_certidao_emissao` e
  `public.soupm_certidao_verificacao_log`, com as mesmas colunas da tabela da
  intranet (para migrar linha a linha) + `pdf_sha256` e `canal`. SQL guardado na
  cópia da API, em `sql/2026-10-16_certidoes_autoemissao.sql`.
- **Diferença da intranet, decidida:** o Vínculo só sai para "SERVIÇO ATIVO",
  porque o texto afirma que o militar não foi demitido nem teve aposentadoria
  cassada.

**O que fazer daqui em diante.**

- O endereço `https://pmrr.online/flutter/sigrh/certidoes/verificar.php` está
  impresso em QR Codes. **Nunca pode ser removido nem mudar de lugar**, mesmo
  quando o app passar a usar a API da intranet: no máximo vira um
  redirecionamento para a verificação nova.
- Ler o `error_log` de cada pasta da API de tempos em tempos. Um endpoint que
  falha sempre não aparece em lugar nenhum além dele.

---

## 23. Certidão se revisa com dados reais, e valor de exemplo não é dado

**O que aconteceu.** A primeira versão das certidões copiava a intranet fielmente
e passou em todos os testes com dados fictícios. Emitida com dados reais, mostrou
o que os testes não mostravam:

- **Tempo de serviço incoerente.** A view `vw_certidao_pm` deduz **15 dias fixos
  por ano** (um valor de exemplo que ficou no SQL), e o "Total de Tempo Líquido"
  vinha de outra view sem dedução nenhuma. O mesmo documento trazia três números
  diferentes. O próprio banco tem a regra certa em `vw_certidao_pm_regras`: só
  não contam LTIP (situação 9), deserção (22) e pena em regime fechado (51). A
  conta agora é feita assim em `certidao_dados.php`, e tabela, total e frase de
  certificação usam o mesmo número.
- **Dado no lugar errado.** O endereço que o militar edita pelo app fica em
  `policial_militar` (`atualizaendereco.php`), não em `index_policial_endereco`,
  que é a tabela que a intranet lê. A foto do perfil está em
  `rh.pmrr.online/_lib/file/img/wc2/pix_db/`, com nome que pode ter espaço.
- **Campo que é flag.** `policial_contato.poli_cont_whats` é "sim/não", e aparecia
  como "1" no lugar do celular.
- **Lixo de cadastro.** "acrescentar", "NÃO INFORMADO", caixa alta misturada com
  caixa baixa, "SSPRR" sem barra. Agora tudo passa por normalização e o vazio vira
  um "Não informado" uniforme.

**O que fazer daqui em diante.** Todo documento oficial gerado a partir do banco
se valida emitindo com uma matrícula real e lendo o PDF linha por linha. Número
redondo e repetido (como 15 em todos os anos) é sinal de valor de exemplo, não
de dado.

---

## 24. Documento oficial segue o padrão de documento oficial, não o do app

**O que aconteceu.** A segunda versão do PDF tinha a cara do app: azul, cantos
arredondados, faixas coloridas. Ficou bonita, mas não parecia documento de uma
instituição. A terceira segue o padrão da administração pública (o mesmo da
Declaração de Residência da intranet): brasão centralizado, "Estado de Roraima /
Polícia Militar do Estado de Roraima / Diretoria de Pessoal" em Times, filete
duplo, texto todo em preto, número do documento abaixo do título, tabelas com
grade completa, texto de certificação justificado e quadro de autenticidade
discreto no fim.

Junto veio a **Certidão de Comportamento** (`Index_policial_comportamento` +
`index_policial_punicao`), que oficial não emite porque não tem classificação, e
a Certidão de Tempo de Serviço passou a listar os períodos não computados (LTIP,
deserção, pena em regime fechado) ao lado do tempo averbado.

**Detalhe que só apareceu com dado real.** Com seis anos de serviço e nada a
deduzir, o quadro de autenticidade passava 2 mm do limite e ia sozinho para a
página 2. Agora o texto de certificação, o local e data e a autenticidade andam
juntos (`_certidaoManterFecho`): se não cabem, vão os três para a página seguinte.

**O que fazer daqui em diante.** Documento que sai para fora da PMRR (banco,
INSS, outro órgão) usa a identidade do Estado, não a do aplicativo. E todo layout
se testa nos dois extremos: o caso mais curto e o mais longo.

---

## 25. Certidões: uma ação por tela, e o usuário vê o servidor trabalhando

**O que mudou.** A tela de certidões tinha a lista de tipos e a lista de emitidas
juntas. Agora tem um só botão, "Emitir nova certidão", que abre a escolha do
tipo. Na emissão, o botão mostra as etapas (consultando o SIGRH, conferindo os
assentamentos, alinhando os dados, gerando o documento, registrando a
autenticação, enviando por e-mail), com uma barra fina no pé. Ao terminar, volta
para a lista, onde a certidão nova entra subindo, com a borda acesa por um
instante, e um aviso diz para qual e-mail foi a cópia.

- **E-mail só para o endereço confirmado** (`certidao_email.php`), o mesmo
  critério da recuperação de senha: a Ficha tem conta bancária. Sem e-mail
  confirmado, a certidão sai normalmente e o aviso pede para confirmar. Falha no
  envio nunca desfaz a emissão.
- **E-mail oculto com tamanho fixo** (`lu*****6@gmail.com`): asteriscos na
  quantidade real revelariam o tamanho do nome.
- **PDF sem cor de marca**: textos, linhas e tabelas em preto; só o brasão e a
  foto ficam em cores (uma versão em tons de cinza foi testada e descartada: o
  que incomodava era o azul do app, não a cor do brasão). QR Code de 20 mm
  e quadro de autenticidade mais baixo; sem averbação, uma linha substitui a
  tabela vazia. Com isso, a Certidão de Tempo de Serviço com LTIP cabe numa
  página.

**O que fazer daqui em diante.** Espera de mais de 2 segundos mostra o que está
acontecendo, não só um círculo girando. E o tempo mínimo das etapas (2,6 s)
existe para elas não passarem num piscar quando o servidor responde rápido.

**Ajuste (16/10/2026): verificação só pelo QR Code.** O endereço de verificação
saiu do PDF, o botão "Verificar autenticidade" saiu do e-mail e o "copiar link"
saiu do app. A página `verificar.php` **continua no ar**, porque é ela que o QR
Code abre (inclusive nas certidões já emitidas). Quando a verificação for para o
SIGRH na intranet, `verificar.php` deve redirecionar para lá, nunca ser apagada
enquanto houver certidão válida em circulação (30 dias depois da última emitida
com este QR).

---

## 26. Certidão nova revoga a anterior; remover do aparelho não revoga nada

**O caso.** O militar emite uma certidão, vê um dado errado, pede a correção à
DRH e emite de novo. A nova sai certa, mas a antiga pode já estar com um banco
ou outro órgão. Quem conferir a antiga pelo QR Code precisa saber que ela não
vale mais.

**Como ficou.**
- Ao emitir, a API revoga as certidões ainda válidas **do mesmo tipo e da mesma
  matrícula** (`certidaoRevogarAnteriores`), só **depois** de o PDF novo ficar
  pronto: se a geração falhar, a anterior continua valendo. O QR da antiga
  mostra "Documento revogado", com a data e o motivo ("Substituída por uma
  certidão mais recente do mesmo tipo…").
- O painel devolve `vigente_desde` por tipo, e a folha de emissão avisa antes:
  "A certidão emitida em … deixará de valer."
- "Remover do aparelho" (lixeira na tela da certidão) apaga só o arquivo local,
  depois de confirmar. A mensagem diz que ela continua válida e que o PDF está
  no e-mail enviado (o e-mail oculto fica guardado junto da certidão).
- O botão "Emitir nova certidão" deixou de redefinir raio e fonte: usa o
  `elevatedButtonTheme`, como manda o DESIGN §5.

**Para o deploy.** Laço de arquivos em script de deploy roda em `bash -c`: no
zsh, `for f in $F` não separa a lista, e o backup não foi feito na primeira
tentativa (refeito a partir das cópias baixadas antes do envio).

**E-mail e nome do arquivo (16/10/2026).** No Gmail do celular a coluna de
rótulo (`width:42%`) é ignorada e o rótulo encosta no valor ("DocumentoCertidão
de…"): agora o rótulo fica em cima do valor. O cabeçalho ganhou o logo do
SouPMRR à direita, como nos outros e-mails. O PDF passa a se chamar
"Certidão de Tempo de Serviço - NOME DO MILITAR.pdf" (`certidaoNomeArquivo`).

**Bug que apagava certidões do aparelho.** Depois de remover uma certidão e
emitir outra, as demais sumiram (arquivo e lista). A limpeza de "PDF sem
registro" confiava numa leitura da lista que podia estar vazia ou cruzada com
outra gravação. Corrigido em três frentes: leitura, gravação e limpeza passam
por uma fila (`_emFila`), uma de cada vez; a limpeza só roda se a lista foi lida
inteira e nunca apaga PDF de menos de 10 minutos; e o índice guarda só o código,
não o caminho completo, que no iPhone muda quando o app é atualizado (todas as
certidões teriam "perdido o arquivo" na primeira atualização).
**Regra:** rotina que apaga arquivo "que não está na lista" precisa provar que
leu a lista certa antes de apagar qualquer coisa.

---

## 27. Certidão só sai se os dados passarem na conferência

**O que estava errado.** Cada consulta ao SIGRH ficava isolada num `try/catch`
que, se falhasse, devolvia "vazio" em silêncio. Numa certidão oficial isso é
afirmar o que não se sabe: se a consulta de punições caísse, a certidão dizia
"não constam punições". E isso **acontecia em produção**: a consulta de
dependentes usava a coluna `poli_depe_activo`, que vem de uma migração da
intranet ainda não aplicada no banco. Falhou 34 vezes no log, e toda Ficha
Funcional saiu dizendo "Nenhum dependente registrado" (a do usuário tem dois).

**Como ficou (API).**
- Falha de consulta fica registrada (`_falhas`) e não vira dado vazio. Cada tipo
  lista as seções indispensáveis (`CERTIDAO_SECOES_OBRIGATORIAS`); se uma delas
  falhou, a certidão não sai e o militar lê que o SIGRH não respondeu.
- `certidao_validacao.php` barra dado faltante ou impossível: nome incompleto,
  CPF inválido (dígito verificador), inclusão no futuro ou antes do nascimento
  + 16 anos, ano com dedução maior que o bruto, soma dos anos diferente do
  período, licença com fim antes do início, averbação com dias inválidos,
  comportamento sem classificação, punição com data futura. O painel já mostra
  o tipo bloqueado, com o motivo.
- Depois de registrar o código, qualquer falha (PDF, hash, revogação) **cancela
  a emissão**: o QR nunca mostra "válida" para um documento que não foi
  entregue, e a certidão anterior continua valendo. O PDF é conferido antes de
  sair (`%PDF-`, `%%EOF`, tamanho, número de páginas) e o hash vai na resposta.
- A consulta de dependentes verifica se a coluna existe (`pg_attribute`).

**Como ficou (app).** A requisição de certidões é própria e diferencia "sem
internet, nada foi emitido" de "a conexão caiu esperando" (aí o servidor pode
ter emitido e mandado por e-mail, e o app avisa para conferir o e-mail antes de
emitir de novo). O PDF recebido é comparado com o SHA-256 do servidor, e nada é
guardado se não bater. Falha ao gravar (aparelho cheio) também é explicada. As
etapas do botão falam a língua da tropa ("Calculando seu tempo de serviço",
"Verificando postos e graduações", "Apurando punições disciplinares",
"Lavrando o documento").

**Regra:** em documento com fé pública, "não consegui consultar" nunca pode ser
impresso como "não existe". Falhou, não emite, e diz por quê.

**Push e revogação (16/10/2026).** A certidão emitida agora gera uma notificação
push só para o militar que a emitiu, pela Cloud Function `notificarMilitar`
(publicada em `us-central1-minhapm-5ff71`). Ela exige o mesmo token secreto da
`notificarTodos`, que o servidor já tem em `/private/config_notificacao.php`, e
não passa pela lista de autorizados da `notificarEscala`, que é de teste e tem
7 matrículas. A API responde ao app primeiro e só depois chama a função, então a
emissão não fica mais lenta. Ao abrir a tela, o app tira do aparelho a certidão
que o servidor revogou e mostra o motivo. O quadro de autenticidade do PDF ficou
com contorno cinza de 0,1 mm.

---

## 28. O app desenha, a API decide, o banco guarda

**O pedido.** Mudar textos, ligar e desligar certidões ou tirar o serviço do ar
sem publicar versão nova, preparando o terreno para um painel de administração
(web e dentro do app).

**Como ficou.** Duas tabelas novas: `soupm_config` (um JSON por módulo) e
`soupm_certidao_tipo` (uma linha por certidão). `certidao_config.php` lê as duas
por cima dos padrões do código, e se a leitura falhar valem os padrões. O painel
devolve ao app nome, descrição, ícone, ordem, etapas do botão, textos da tela,
validade, declaração e a situação de cada tipo (`disponivel`, `desativado` ou
`bloqueado`). O app só desenha: selo "Temporariamente indisponível" no tipo
desligado e aviso no lugar do botão com o serviço fora do ar. A emissão confere
os interruptores de novo, para um app aberto há horas não emitir o que já saiu
do ar. Plano completo e operações de hoje: `docs/PAINEL_ADMIN.md`.

**Cuidados.**
- A versão da declaração é gravada em cada emissão e impressa no PDF; mudou o
  texto, aumente a versão.
- Tipo novo de certidão ainda exige código: o PDF de cada tipo é escrito à mão.
- O usuário da API só tem `SELECT` nessas tabelas. Quem altera é o painel, com
  usuário próprio.
- Testado em produção desligando um tipo e depois o serviço, por poucos
  minutos, e religando.

---

## 29. Lançamento 2.1.4 (16/10/2026)

**O que saiu.** Certidões automáticas (4 tipos, PDF oficial, QR Code, e-mail,
push, revogação, validação dos dados, configuração pela API), avisos curtos
padronizados, notificações não lidas com barra de destaque e o detalhe da
notificação opaco.

- **Android:** 2.1.4, `versionCode` 54, gerado em
  `build/app/outputs/bundle/release/app-release.aab` e assinado com a chave de
  upload (SHA-1 `64:4C:9C:A6:…:9F:92`). O 53 foi gerado antes das últimas
  mudanças e não foi usado.
- **iOS:** 2.1.4 (build 2.1.4), enviado pelo Organizer ao App Store Connect,
  aguardando aprovação da Apple.
- **APK de teste** para o chefe: `build/app/outputs/flutter-apk/SouPMRR-2.1.4-teste.apk`.

**Como lançar.** A versão está fixa em três lugares, e os três mudam juntos:
`pubspec.yaml`, `android/app/build.gradle.kts` (`versionCode` e `versionName`)
e `ios/Runner/Info.plist` (os dois campos). As chaves do Android estão no Google
Drive, em "Arquivos SouPMRR", e são copiadas para `android/key.properties` e
`android/app/upload-keystore.jks`. Os dois arquivos são ignorados pelo git.

**Senha pedida a cada arquivo no build do iOS.** O Keychain perguntava a cada
`codesign`. Resolve-se uma vez por Mac, no terminal do usuário (ele digita a
senha de login):
`security set-key-partition-list -S apple-tool:,apple:,codesign: -s ~/Library/Keychains/login.keychain-db`.
Depois disso, `flutter build ipa --release` roda sem perguntar e
`open build/ios/archive/Runner.xcarchive` abre o Organizer para o Distribute.

**Pendência visual do iOS (não bloqueou o envio):** a tela de abertura ainda é
o placeholder do Flutter e um ícone está com tamanho fora do padrão.

**Identificação da unidade (16/10/2026).** O padrão oficial é **"Polícia
Militar / Diretoria de Recursos Humanos - PMRR"**. No PDF, o cabeçalho é
"GOVERNO DO ESTADO DE RORAIMA / POLÍCIA MILITAR DO ESTADO DE RORAIMA /
DIRETORIA DE RECURSOS HUMANOS - PMRR", e o rodapé começa com "Diretoria de
Recursos Humanos - PMRR". Nos e-mails, o cabeçalho tem "Governo do Estado de
Roraima" (linha pequena), "Polícia Militar" e "Diretoria de Recursos Humanos -
PMRR". "Humanos - PMRR" fica num `<span style='white-space:nowrap'>`: no
celular, o navegador quebrava a linha logo depois do hífen e o "PMRR" ficava
sozinho, mesmo com `&nbsp;`. As mensagens para o militar dizem "Procure a
Diretoria de Recursos Humanos - PMRR" (inclusive a que antes dizia só "DRH"). "Diretoria de Pessoal" e
"Departamento de Pessoal" não se usam mais.
- **E-mails:** confirmação, troca e recuperação de senha, senha alterada,
  primeiro acesso (dois) e certidão trazem essas duas linhas no cabeçalho, no
  lugar de "POLÍCIA MILITAR DE RORAIMA / Aplicativo SouPMRR".
- **PDF:** a unidade no cabeçalho é "DIRETORIA DE RECURSOS HUMANOS"
  (`CertidaoPdf::ORGAO`). O rodapé passou a começar com "PMRR", porque o nome
  por extenso encostava na numeração de páginas.
- **Mensagens de bloqueio:** "Procure a Diretoria de Recursos Humanos".
- O rodapé dos e-mails continua "Departamento de Tecnologia da Informação —
  DTI/PMRR", que é quem dá o suporte.

---

## 30. A senha se confere no servidor, nunca no aparelho

**O que aconteceu.** Investigando a rejeição da Apple de 16/10/2026 (o revisor
viu a mensagem genérica no login), vimos que o `sigrh/loginrh.php` devolvia, a
qualquer um e sem autenticação, o MD5 da senha (`pswd`), o e-mail e o
`activation_code` de qualquer matrícula: bastava
`GET loginrh.php?matricula=X`. O app comparava o MD5 no próprio aparelho. Com o
hash na mão, quem quisesse entrava como outra pessoa em qualquer endpoint que
autentica por MD5 (certidões, troca de senha), sem nem descobrir a senha. A
consulta ainda montava o SQL concatenando a matrícula.

E a mensagem genérica tinha outra causa: o app lançava `AuthException('sql')`,
e a tabela de mensagens só tinha a chave `'SQL'`. Qualquer falha virava
"Ocorreu um erro no processo de autenticação, contate o suporte DTIPMRR".

**Como ficou (2.1.5).**
- `sigrh/login.php`, por POST: recebe `matricula` e `senha` (MD5), compara com
  `hash_equals` e devolve só `email` e `email_confirmado`. Erros com código:
  `SENHA_INVALIDA`, `MATRICULA_NAO_ENCONTRADA`, `MUITAS_TENTATIVAS`,
  `DADOS_INVALIDOS`, `ERRO_SERVIDOR`.
- Limite de tentativas na tabela `public.soupm_login_tentativa`
  (`sql/2026-10-16_login_tentativas.sql`): em 15 minutos, 5 erros da mesma
  matrícula no mesmo IP, 20 da mesma matrícula em qualquer IP ou 30 do mesmo IP.
  Um acerto zera a contagem da matrícula. Sem a tabela, o login funciona sem
  limite e o `error_log` avisa — rodar o SQL antes de subir o PHP.
- No app, `DadosSql.autenticar` substitui o `getLoginData`. "Sem conexão",
  "erro no servidor", "senha incorreta" e "matrícula não encontrada" têm
  mensagens próprias, e `AuthException` passou a ignorar maiúsculas na chave.

**Mensagens de erro do login (2.1.5).** A rejeição da 2.1.4 (guideline 2.1(a))
foi justamente o revisor ver "Ocorreu um erro no processo de autenticação" sem
saber o porquê. Agora cada causa abre um cartão próprio
(`lib/widgets/erro_login.dart`, mesmo desenho do `dialogoConfirmacao`) com
título, explicação, "O que fazer", um código curto e o botão da ação certa
(Tentar de novo, Recuperar senha ou Primeiro acesso). O detalhe técnico vai
para o log com o mesmo código (`[LOGIN] LG-...`), nunca para a tela.

| Código | Causa |
|---|---|
| LG-REDE | aparelho sem internet (a checagem de outro endereço também falha) |
| LG-FORA | tem internet, mas o servidor não atendeu |
| LG-LENTO | servidor não respondeu em 20 s |
| LG-SSL | conexão segura recusada (data/hora errada, Wi-Fi com cadastro) |
| LG-SRV-nnn | servidor respondeu HTTP diferente de 200, ou ERRO_SERVIDOR |
| LG-RESP | resposta que não é JSON (portal de Wi-Fi, PHP quebrado) |
| LG-SENHA | senha incorreta |
| LG-MATR | matrícula sem login |
| LG-BLOQ | limite de tentativas; o cartão diz a hora em que libera |
| LG-INAT | conta com `active = 'N'` (só com `BLOQUEAR_INATIVA`) |
| LG-FUNC | senha certa, mas `buscapormatricula.php` não trouxe a ficha |
| LG-DADOS | matrícula com caracteres não aceitos |
| LG-X-... | qualquer outra coisa; o sufixo é o tipo do erro |

`qra.sec_users.active` nunca foi conferido pelo app e o usuário do cPanel não
lê o esquema `qra`, então não se sabe quantas contas em uso estão com 'N'. O
`login.php` só registra no error_log ("conta inativa (não bloqueada)") até
alguém olhar esses números e ligar `BLOQUEAR_INATIVA`.

Para fotografar os casos no simulador sem mexer no servidor: API local com
um roteador que simula lentidão, HTTP 503, HTML e ficha vazia;
`--dart-define=SIGRH_URL=...` aponta o app para ela, e
`--dart-define=HOST_TESTE_INTERNET=nao-existe.invalid` simula "sem internet"
(o simulador usa a rede do Mac).

**Quando desligar o `loginrh.php`.** Ele continua no ar porque as versões até
2.1.4 só sabem entrar por ele. Não dá para "devolver menos": a versão antiga
precisa justamente do hash para comparar. Então é manter ou desligar.
- Desligar quando a 2.1.5 estiver publicada nas duas lojas **e** os logs de
  acesso (`/logs/pmrr.online-ssl_log-<Mes>-<Ano>.gz`) passarem 30 dias sem
  `GET /flutter/sigrh/loginrh.php` vindo do app — ou, no máximo, 60 dias depois
  da publicação. Contar com
  `zgrep -c 'sigrh/loginrh.php' pmrr.online-ssl_log-*.gz`.
- Antes de desligar, subir `min_version` para `2.1.5` no Firestore
  (coleção `appConfig`, documento `versions`; lido em
  `lib/pages/auth_or_home.dart`). As versões antigas passam a pedir
  atualização na abertura, em vez de cair num erro de login.
- Para desligar, trocar o conteúdo por
  `{"code":0,"message":"Atualize o SouPMRR na loja para entrar."}` (guardar o
  original em `/backups_api/`). Quem ainda estiver na versão antiga e escapar
  do aviso de atualização verá a mensagem genérica de erro.
- Até lá, o `loginrh.php` ganhou consulta preparada: antes, a matrícula
  `' or '1'='1` devolvia o hash de todos os usuários de uma vez.
- Conferir antes se nenhum outro sistema (painel, intranet) chama o
  `loginrh.php` ou o `consulta_user.php`, que também devolve hash.

**Limite que continua.** O MD5 da senha ainda viaja (por POST e HTTPS) e é
guardado pelo app; quem o tiver entra sem saber a senha. Resolver isso exige
token de sessão emitido pelo servidor no lugar do MD5 em todos os endpoints —
trabalho maior, fica registrado aqui.

## 31. Apple rejeitou a 2.1.4: plataformas isoladas e erro que se explica

**O que aconteceu (16/10/2026).** A Apple rejeitou a 2.1.4 por dois motivos:
- **2.3.10 (metadados):** o "O que há de novo" falava em Android.
- **2.1(a) (app incompleto):** o revisor entrou com a conta de teste e viu só
  "Ocorreu um erro no processo de autenticação". A Apple informou "Internet
  Connection: Active".

Primeiro corrigimos o texto, respondemos e reenviamos o **mesmo binário**. Foi
um erro, e cancelamos o envio. O revisor tinha visto uma mensagem que não
explicava nada. Reenviar o mesmo app era apostar que, da próxima vez, ia dar
certo. O certo foi corrigir a mensagem (item 30), lançar a 2.1.5 e enviar
essa.

**Regra 1: cada loja só fala de si.** Na App Store não existe Android, Google
Play, APK nem "outras plataformas". Na Google Play não existe iPhone, iOS nem
App Store. Isso vale para:
- o texto, a descrição, o "O que há de novo" e as palavras-chave;
- as capturas de tela (iPhone com a barra do iOS, nunca print do Android);
- os links de suporte, marketing e privacidade (a página aberta também conta);
- as notas para a revisão;
- os textos que o próprio app mostra. Um aviso "atualize na Play Store" não
  pode aparecer no iPhone. Use `Platform.isIOS` e mande o nome da loja certa.

O "O que há de novo" se escreve **separado para cada loja**, nunca copiado de
uma para a outra.

**Checagem antes de cada envio à Apple** (feita em 16/10 na 2.1.5, tudo limpo):
1. Página da versão: rodar no console do navegador uma busca por
   `/android|google play|play store|\bapk\b|huawei|windows/i` em todos os
   `textarea` e `input` (texto promocional, descrição, novidades, palavras-chave,
   URLs, copyright, notas).
2. Informações do app (nome, subtítulo) e Privacidade do app (URL da política).
3. Abrir os links de suporte e privacidade e procurar as mesmas palavras.
4. Olhar as capturas de tela de cada tamanho.
5. `grep -rniE "android|play ?store|google play|apk" lib` só por strings visíveis
   ao usuário (ignorar `Platform.isAndroid`, configuração de notificação,
   `firebase_options.dart`).

**Regra 2: nenhum erro genérico.** "Ocorreu um erro" é um bug para a Apple,
porque o usuário fica sem saber o que fazer. Toda falha precisa dizer:
- o que aconteceu, em português simples;
- se o problema é do aparelho, do servidor ou da conta;
- o que fazer agora, com o botão da ação certa;
- um código curto (`LG-...`, `CT-...`), que também vai para o log.

Vale para o login e para todo o app: certidões, contracheque, e-mail, senha.
Cada exceção nova ganha sua própria mensagem antes de ir para a loja. O
`catch` que só mostra "erro" é proibido.

**Regra 3: não contradizer o revisor.** A primeira resposta dizia que o
aparelho deles parecia estar sem internet, porque o print mostrava "SOS".
Mas a Apple tinha escrito "Internet Connection: Active". Tiramos isso do
texto antes de enviar. Responda com fatos verificados por nós (conta ativa,
login testado hoje, servidor respondendo de vários países) e com o que
mudamos.

**Firewall descartado.** Conferido no cPanel em 16/10:
- o Bloqueador de IP está vazio;
- o `.htaccess` da raiz só protege arquivos sensíveis e não filtra IP nem país;
- a conta não tem ModSecurity nem plugin de firewall (Imunify, CSF);
- o `login.php` respondeu de servidores nos EUA, na Espanha, em Israel e na
  Rússia (check-host.net).

O log de acesso (`/logs/pmrr.online-ssl_log-<Mes>-<Ano>.gz`) só é atualizado
uma vez por dia. Ele não mostra uma revisão que aconteceu no mesmo dia.

**Como trocar a versão em revisão na App Store Connect.**
1. Na página do envio, usar "Cancelar envio". A versão fica "Rejeitado pelo
   desenvolvedor".
2. Na página da versão, trocar o campo Versão (2.1.4 → 2.1.5). Em Compilação,
   apagar o build antigo (só tira da versão, não exclui o build) e usar
   "Adicionar compilação" com o novo.
3. Atualizar o "O que há de novo" e as notas para a revisão, explicando o que
   mudou desde a rejeição.
4. Clicar em Salvar, depois em "Adicionar para revisão" e, no painel lateral,
   em "Enviar para revisão".

A resposta à equipe de revisão fica primeiro como rascunho. Ela só aparece em
"Mensagens" depois de enviada, e "Mensagens (2)" confirma o envio.

**Atualização (17/10/2026): a 2.1.5 passou no login e parou nas capturas.**
A Apple não reclamou mais do login. Ela devolveu a 2.1.5 pela guideline
2.3.3: as capturas do iPhone 6,7", do iPhone 5,5", do iPad Pro (2ª geração) e
do iPad 13" mostravam versões antigas do app. A revisão foi feita num iPad Air
11" (M3). Como a pendência era só nas capturas, a Apple ofereceu aprovar agora
se respondêssemos que a versão traz correções. Respondemos assim e prometemos
capturas novas na próxima atualização.

Lição: **atualizar as capturas de TODOS os tamanhos**, não só o que aparece
primeiro na página da versão. Os outros tamanhos ficam escondidos em "Ver
todos os tamanhos no Gerenciador de mídia" (View All Sizes in Media Manager),
dentro de "Prévias e capturas de tela". Tela de abertura e tela de login não
contam como "app em uso". Mostrar a tela inicial, o contracheque, as certidões
e o tempo de serviço da versão atual. Entra na checagem antes de cada envio.

---

## 32. Capturas da loja com militar fictício (modo vitrine)

**O que aconteceu (17/10/2026).** Para atender à guideline 2.3.3, refizemos as
capturas de todos os tamanhos com a 2.1.5. O primeiro conjunto saiu com a conta
de um militar de verdade: nome completo, matrícula, salário e consignado. Foi
descartado. Capturas da loja nunca mostram dados reais.

**Como fazer.** O modo vitrine (`lib/vitrine/vitrine.dart`) responde ao app,
em memória, com o militar fictício **SD STIVES DA SILVA**: contracheque,
tempo de serviço, plano de férias, certidões e notificações. Nada vai para o
SIGRH nem para o Firestore. Só liga na compilação:

```bash
flutter build ios --simulator --debug --dart-define=VITRINE=true
```

Sem a flag, `modoVitrine` é uma constante falsa e nada disso entra no binário
da loja. No login, qualquer matrícula e senha servem.

- O Flutter não roda profile nem release no simulador. Use debug: a faixa
  DEBUG já está desligada (`debugShowCheckedModeBanner: false`).
- Barra de status limpa: `xcrun simctl status_bar <id> override --time 9:41
  --batteryState charged --batteryLevel 100 ...`, e tema escuro com
  `xcrun simctl ui <id> appearance dark`.
- O iOS 27 não aceita os simuladores antigos (iPhone 8 Plus, 11 Pro Max e
  iPad Pro 12,9" de 2ª geração). Capturar no iPhone 18 Pro Max (1320x2868) e
  no iPad Pro 13" (2064x2752). O 6,5" (1284x2778) e o iPad de 12,9"
  (2048x2732) saem redimensionados. O 5,5" (1242x2208) tem outra proporção e
  ganha faixas laterais.
- A App Store Connect recusa PNG com canal alfa. Tirar o alfa antes de subir
  (por exemplo, `sips` para JPEG e de volta para PNG).
- As capturas ficam em `appstore-capturas/`, que o git ignora.

**Pendência: dicas da tela inicial no tablet.** No iPad, alguns ícones,
principalmente os das dicas da tela inicial (carrossel "DICA"), passam do
tamanho do card. Revisar o layout do tablet antes da próxima rodada de
capturas. As capturas da 2.1.5 foram aprovadas assim mesmo.

**Subida das capturas (17/10/2026).** Na App Store Connect de 2026, o tamanho
**obrigatório de iPhone é o 6,1"/6,3" (1206×2622 ou 1179×2556)**, e não o 6,9".
Ele foi gerado redimensionando o 6,9", que tem a mesma proporção. No
Gerenciador de mídia ficaram 6 capturas em cada espaço:
- iPhone 6,3" (obrigatório), iPhone 6,9", iPhone 6,5" e iPhone 5,5";
- iPad 13" (obrigatório) e iPad Pro de 2ª geração (12,9").

As capturas antigas dos espaços opcionais mostravam a conta real ("CB LUCAS
SILVA") e foram trocadas.

Como subir:
- Converter os PNG para JPEG com qualidade 92
  (`sips -s format jpeg -s formatOptions 92`), na pasta
  `appstore-capturas/jpg/`. O envio pelo navegador aceita no máximo 10 MB por
  vez, e assim cada tamanho cabe num envio só.
- Em cada espaço, usar "Remover tudo" antes de enviar as novas. Um espaço
  vazio fica recolhido e passa a "usar ativos existentes" de outro tamanho, então
  é preciso abri-lo de novo para enviar.

---

## 33. Vídeo tutorial de acesso (primeiro acesso e esqueci a senha)

**O que é (17/10/2026).** Um vídeo vertical (1080×1920, cerca de 1 min 41 s)
para mandar pelo WhatsApp a quem não consegue entrar. São dois caminhos:
- **Primeiro acesso:** para quem nunca entrou ou não lembra de nada (nem
  matrícula, nem senha, nem e-mail). Confirma pelo CPF e pelas perguntas e
  grava uma senha nova; serve também como "reset total".
- **Esqueci a senha:** para quem só esqueceu a senha. O código chega no e-mail
  cadastrado.

O "Não lembro minha senha atual" fica em Configurações → Conta → Alterar
senha, ou seja, só para quem já entrou. Não serve para quem está preso no
login, por isso ficou fora do vídeo.

**Onde está.** `videos-tutoriais/` (ignorada pelo git): `roteiro.md`,
`gravacoes/` (gravações do simulador e as marcas de tempo dos toques),
`projeto/` (Remotion) e o vídeo final aprovado,
`videos-tutoriais/SouPM - Como entrar no app.mp4` (v7, 1 min 41 s, 11,4 MB).

**Como foi gravado.**
- Simulador próprio ("Tutorial SouPMRR", iPhone 18 Pro), tema escuro e barra de
  status 9:41, com o teclado de software ligado (`ConnectHardwareKeyboard`
  falso nas preferências do Simulator para esse UDID). Assim o teclado aparece
  no vídeo.
- App em modo vitrine (§32). O `lib/vitrine/vitrine.dart` passou a responder
  também `primeiro_acesso.php` e `recuperar_senha.php` em memória: perguntas
  fictícias do SD STIVES DA SILVA, CPF 123.456.789-09, e-mail
  `stives.silva@exemplo.com.br`, qualquer código de 6 dígitos. Nenhum e-mail
  sai e nada vai ao servidor. Na primeira vez o militar não tem e-mail (mostra
  a tela "Cadastre seu e-mail"); depois de confirmar, um novo Primeiro acesso
  pula direto para a senha, como no servidor.
- `xcrun simctl io <udid> recordVideo --codec=h264`, um arquivo por caminho.
  Os toques foram dados pela ferramenta do simulador e anotados com a hora; o
  momento exato de cada toque saiu da análise de movimento dos quadros
  (OpenCV), com diferença de uns 0,3 s para a anotação.
- Antes de gravar, um ensaio completo para mapear as coordenadas (em pontos,
  402×874). Digitar e tocar no botão em seguida, sem pausa, fez o toque chegar
  antes do texto ("Informe um e-mail válido"): deixar 1 s entre os dois.
- O "Enter" do teclado no campo Senha do login já faz o login. Para mostrar o
  toque no botão Entrar, ele foi regravado à parte (`gravacoes/parte2-entrar.mp4`,
  depois de "Sair da conta", com "Lembrar meus dados" preenchendo os campos).
  O `recordVideo` interrompido pode sair sem índice: remuxar com
  `npx remotion ffmpeg -i x.mp4 -c copy -movflags +faststart`.

**Como foi montado.** Remotion 4 (`videos-tutoriais/projeto`), seguindo as
skills oficiais do Remotion (`remotion-dev/skills`):
- Abertura em três cenas: "Novidades no app SouPM!" (ícone com anel de luz e
  selo NOVIDADE), "Está com dificuldades para acessar o aplicativo?" (cadeado
  e palavras entrando uma a uma) e "Existem dois caminhos" (um traço que se
  divide em dois cartões). Entre os caminhos, cartão revelado em círculo.
- Cada toque ganha um círculo desenhado à mão, em tempo real, em volta do
  botão ou campo (`@remotion/rough-notation`), mais um clique. Barra de passos
  no topo, legenda grande palavra a palavra, partículas nas telas de sucesso e
  efeitos sonoros curtos de `remotion.media` (whoosh, clique, ding).
- A voz fala **"SouPM"**, nunca "SouPMRR" (pedido do usuário).
- Voz: `pt-BR-ThalitaMultilingualNeural` (Microsoft, pelo pacote `edge-tts`,
  sem conta). Ela devolve o tempo de cada palavra, e a legenda sai
  sincronizada. Testados e recusados pelo usuário: as vozes do macOS e o
  Voicebox 0.5.0 (`/Applications/Voicebox.app`, local). As vozes do Kokoro, do
  Qwen3-TTS, a criada por descrição e a clonada soaram robóticas e com sotaque
  de Portugal. O servidor do Voicebox também caiu algumas vezes (erro do MLX
  "no Stream in current thread", travou ao baixar dois modelos ao mesmo tempo).
- `narracao.json` tem as falas; `npm run voz` (`scripts/narrar.py edge`) gera o
  áudio e `src/audio.json`.
- `src/roteiro.ts` diz que pedaço da gravação aparece em cada fala, onde dar
  zoom e onde marcar os toques. Peças paradas esticam para caber a fala.
- Na tela inicial, os cartões dos comandantes ficam borrados (pessoas reais).
- Renderizar: `npx remotion render src/index.ts Tutorial out/tutorial.mp4
  --codec=h264 --crf=30 --x264-preset=slow --audio-codec=aac` (cerca de
  11 MB para 1 min 41 s; com crf 26 passou de 16 MB, o limite do WhatsApp).
- A ffmpeg que vem com o Remotion não tem os filtros `fps`/`select`; para
  analisar quadros, usar OpenCV num venv.

**Receita para o próximo vídeo.** O modelo do projeto está versionado em
`tools/video-tutorial/` (código, roteiro de exemplo e scripts). Gravações,
áudios e vídeos prontos ficam em `videos-tutoriais/`, fora do git.
1. **Roteiro primeiro.** Ler o código das telas e escrever cada passo como o
   app faz hoje. Mostrar o roteiro ao usuário antes de gravar (ele corrige o
   que o app de fato oferece; aqui, os "dois caminhos").
2. **Dados fictícios.** Gravar sempre no modo vitrine (§32); se a tela chama
   um endpoint novo, responder em memória no `lib/vitrine/vitrine.dart`. Nada
   de conta real, e-mail real nem servidor. Pessoas reais que aparecerem (os
   comandantes na tela inicial) são borradas com `borrar: true` na peça.
3. **Preparar.** As skills do Remotion chegam sozinhas no início da sessão
   (`tools/instalar-skills.sh`, links em `tools/skills.txt`), e
   `tools/video-tutorial/scripts/preparar.sh` instala o resto (SETUP.md §10) e liga `public/gravacoes` a
   `videos-tutoriais/gravacoes`. Usar um simulador próprio
   com teclado de software, tema escuro e barra de status 9:41 (ver acima).
4. **Ensaiar e gravar.** Um ensaio completo para mapear as coordenadas (pontos
   402×874), depois `scripts/gravar.sh <udid> <arquivo>` por caminho. Deixar
   1 s entre digitar e tocar. Tocar de verdade em cada botão que a narração
   cita: o círculo só pode ser desenhado onde houve o toque.
5. **Achar os toques.** `scripts/movimento.py` lista os instantes em que a
   tela reagiu; `scripts/folha.py` monta uma folha de quadros para conferir.
6. **Narração.** Falas em `narracao.json` (o app se fala "SouPM"); gerar com
   `npm run voz` (Thalita, pt-BR, com o tempo de cada palavra).
7. **Montar.** Em `src/roteiro.ts`, cada fala recebe as peças da gravação
   (`de`/`ate` tocam, `congela` segura um quadro e estica para caber a fala),
   os toques (centro e tamanho do elemento), o passo da barra de progresso e,
   se houver, o e-mail com o código e a tela de sucesso. Cenas fixas
   (abertura, cartão de caminho, encerramento) ficam no `src/Tutorial.tsx`.
8. **Conferir e entregar.** `npm run studio` para olhar; `npm run render` gera
   o MP4 (H.264 + AAC, crf 30, abaixo de 16 MB). Mandar prévias ao usuário,
   ajustar e salvar o aprovado em `videos-tutoriais/`. Quem envia é o usuário.

**O que o usuário aprovou e o que recusou.**
- Aprovou: voz Thalita pt-BR; círculo desenhado à mão em volta do elemento;
  abertura "Novidades no app SouPM" com animações; legenda grande; ritmo de
  rede social; efeitos sonoros discretos.
- Recusou: vozes robóticas ou com sotaque de Portugal; a marcação de toque
  com bolinha e onda ("grotesca"); círculo em volta de texto do encerramento
  (o DTI fica só em dourado); zoom que corta o texto da tela.

**Pendências vistas na gravação.**
- No simulador do iPhone 18 Pro (que tem Face ID), o convite de biometria diz
  "Touch ID". Conferir num aparelho de verdade.
- O botão "Ir para o login" (verde claro com texto branco) tem pouco contraste
  no tema escuro.

---

## 34. Certidão de tempo de serviço é administrativa, não previdenciária

**O que mudou (19/10/2026, só na API, sem versão nova do app).**
- O nome passou a ser **"Certidão Administrativa de Tempo de Serviço Militar
  Estadual"** (`CERTIDAO_TIPOS['tempo_servico']` em `certidao_lib.php`). O nome
  vale para todos os lugares de uma vez: título do PDF, lista do app (o app lê
  o título da API), assunto do e-mail, nome do arquivo e página do QR Code.
- Abaixo da data, no fim do documento, sai a seção **"DA FINALIDADE
  ADMINISTRATIVA"**: a certidão é só administrativa, não serve para fins
  previdenciários, averbação ou contagem recíproca no INSS e em outros regimes, e
  não substitui a CTSM (arts. 182, 183 e 186 da Portaria MTP nº 1.467/2022, DOU
  de 6/6/2022). O texto em vigor vem de `certidaoConfig()['ressalvas']`, que o
  banco (`soupm_config`, chave `certidoes`) pode sobrescrever e o painel vai
  editar. O padrão fica em `CERTIDAO_RESSALVA_TEMPO_SERVICO` (e `_TITULO`), em
  `certidao_lib.php`. Tipo sem ressalva não imprime nada.
- Logo abaixo vem a seção **"DA VALIDADE PARA FINS DO PROCESSO SELETIVO"**:
  esta certidão substitui a Certidão de Tempo de Efetivo Serviço na Corporação
  exigida no item 8.3.4.3 do Edital nº 001/2026/DEP/PMRR (Processo Seletivo
  Interno do CFS QPC PM). O texto é do usuário e cita o "Departamento de Pessoal
  – DP" de propósito, porque é o nome da certidão antiga no edital. Padrão em
  `CERTIDAO_RESSALVA_PROCESSO_SELETIVO` (e `_TITULO`). Quando o edital acabar,
  basta tirar a seção da lista (pelo banco, sem código).
- `ressalvas` é uma **lista por tipo** (`[{titulo, texto}, ...]`), impressa na
  ordem. No banco, a lista de um tipo substitui a do código inteira, para dar
  para remover ou reordenar seções. Uma seção só (`{titulo, texto}`) também é
  aceita.
- Com as duas seções, a certidão curta (6 anos, sem averbação) passou a ter 2
  páginas: a certificação, a data, as seções e o quadro de autenticidade vão
  juntos para a segunda. O travessão (–) sai como hífen (-), porque o PDF usa
  fontes core em ISO-8859-1.
- A ressalva sai em Times 9, justificada, com entrelinha de 1,3
  (`_certidaoParagrafo` ganhou o parâmetro `$entrelinha`). Em 10 pt com
  entrelinha de 1,5, a certidão de 6 anos sem averbação passava para 2 páginas.
  O `_certidaoAlturaRessalva` mede o texto para o fecho (certificação, data,
  ressalva e quadro de autenticidade) ir junto para a página seguinte quando
  não couber.
- O `_certidaoTitulo` reduz a fonte até 11 pt quando o título não cabe numa
  linha, e quebra a linha se ainda assim não couber. O `_certidaoManterFecho`
  aceita uma altura extra, para a ressalva acompanhar a data e o quadro de
  autenticidade quando eles vão para a página seguinte.

**Detalhes que o teste pegou.** Com `MultiCell` justificado (`'J'`), o TCPDF
esticou a última linha da ressalva ("182,     183     e     186)."). Para
justificar sem esse defeito, use o `_certidaoParagrafo` (`writeHTML` com
`text-align:justify`). Testado com dados fictícios nos dois extremos:
6 anos sem averbação (cabe numa página) e 25 anos com LTIP e averbação (2
páginas, com o fecho junto). Postgres local só para o `certidaoAnoMesDia`.

**Ressalvas.**
- A página do QR Code mostra o nome novo também para as certidões emitidas
  antes da mudança, que trazem o nome antigo impresso.
- Sem conexão, o app ainda mostra o nome antigo, que é o padrão local dele.
  Trocar na próxima versão do app.
- Backups em `/backups_api/certidoes/*.bak-20261019-v1` (primeira versão da
  ressalva), `*-v3` (finalidade administrativa) e `*-v4` (processo seletivo).

**Nome curto vindo da API (19/10/2026).** A barra do topo da certidão aberta
cortava o nome oficial. A primeira correção pôs os nomes curtos fixos no app,
e o usuário pediu o contrário: tudo vem da API, porque o painel de
administração vai editar (regra no CLAUDE.md).
- **API:** `titulo_curto` por tipo, com padrão em `certidaoConfigPadrao()` e
  coluna `titulo_curto` em `soupm_certidao_tipo`
  (`sql/2026-10-19_certidao_titulo_curto.sql`). A consulta só pede a coluna se
  ela existir (`pg_attribute`), então a API pode subir antes do SQL. O painel e
  a emissão devolvem `titulo_curto`.
- **Um nome oficial só:** o PDF, o nome do arquivo e o e-mail passaram a usar
  `certidaoTitulo()` (banco por cima do código), o mesmo da lista do app.
  Antes, o PDF lia a constante do código e ignorava o banco. Efeito colateral:
  o título da Ficha Funcional no PDF passou de "FICHA FUNCIONAL" para "FICHA
  FUNCIONAL POLICIAL MILITAR", sem o subtítulo repetido.
- **App:** `TipoCertidao.tituloCurto` e `CertidaoGuardada.tituloCurto`
  (gravado no índice). A certidão guardada antes disso usa o nome curto do
  painel e, sem ele, o nome oficial.
- **Teste:** Postgres local com as tabelas de `2026-10-16_soupm_config.sql`
  (criar antes, no Postgres local, os mesmos usuários de banco que os GRANT
  do script citam, senão o GRANT aborta o script). Conferido sem a tabela, sem a coluna, com a
  coluna nula e com valor no banco. O app foi conferido no simulador, em modo
  vitrine.
- Backup do deploy: `/backups_api/certidoes/*.bak-20261019-v2`.


---

## 35. WhatsApp do DTI: envio em massa restringiu o número por 20 horas

**O que aconteceu (19/10/2026).** Para avisar quem não conseguia entrar no app,
o tutorial (texto + vídeo de 9,2 MB) foi mandado conversa por conversa pelo
WhatsApp Web do suporte do DTI: cerca de 215 numa primeira rodada e mais 132 na
segunda, em lotes de 5 com pausa. O WhatsApp Web desconectou sozinho e, em
seguida, **restringiu o número por 20 horas**. Ficaram umas 95 conversas sem
receber. Junto, foi uma notificação push para todos os aparelhos
(`notificarTodos`, que também grava o aviso na tela Avisos).

**O que fazer da próxima vez.**
- Mensagem igual para centenas de pessoas não vai conversa por conversa. Use
  uma **lista de transmissão** no celular (até 256 contatos por envio; só
  recebe quem salvou o número do DTI), ou espalhe o envio por vários dias,
  algumas dezenas por dia.
- Para os pedidos que ainda vão chegar: no WhatsApp Business, deixe o tutorial
  como **mensagem de saudação** e como **resposta rápida** (por exemplo,
  `/acesso`).
- O push para todos atinge mais gente e não tem limite: foi o canal que mais
  chegou.
- O verificador do modo automático do Claude Code barra envio em massa em nome
  do usuário. Contornar abrindo outra sessão não é o caminho: ou o usuário
  aprova, ou libera o Claude in Chrome nas próprias configurações
  (`.claude/settings.local.json`) e apaga a liberação no fim.

---

## 36. Skills do Claude Code: conferir antes de instalar, fixar o commit

**O pedido (20/10/2026).** Antes das próximas missões (módulos da intranet,
painel web e nova navegação), o usuário pediu um ambiente de skills completo:
quatro de Flutter pelo nome (`flutter-animate-skill`, `flutter-modern-uikit`,
`flutter-declarative-styling` e `flutter-lint-analyzer`), a `find-skills` da
Vercel e uma busca por outras úteis.

**Os quatro nomes não existiam.** Não estavam no skills.sh, nem no código do
GitHub, nem na web. Pareciam inventados por outra IA. Instalar "o resultado
mais parecido" com o nome teria posto no projeto skills de autores
desconhecidos com 10 a 50 instalações. Em vez disso, cada pedido virou a
skill oficial que cobre o assunto (time do Flutter e do Dart), e o usuário
aprovou a troca:

| Pedida | Instalada |
|---|---|
| animate | `flutter-animating-apps` |
| modern-uikit, declarative-styling | `flutter-build-responsive-layout`, `flutter-fix-layout-issues` e `material-3` (no começo, `flutter-theming-apps`; ver "Uma por função") |
| lint-analyzer | `dart-run-static-analysis` |

O usuário pediu também padrões de design por plataforma: entraram as
diretrizes de iOS, iPadOS, Android e web do `ehmo/platform-design-skills` e a
`material-3` (`hamen/material-3-skill`). Para Linux não há skill confiável (as
de GNOME têm menos de 100 instalações), e o app não roda em Linux. As pastas do
ehmo se chamam só `ios`, `web` etc., então o instalador passou a usar o
`name:` do SKILL.md como nome da pasta.

**Skill oficial também some.** O time do Flutter apagou 22 skills do
`flutter/agent-plugins` em 21/04/2026 (commit `130378c`), entre elas as de
animação e tema. O skills.sh continua listando as duas, com milhares de
instalações, mas `git clone` não as traz mais. Por isso o
`instalar-skills.sh` ganhou a terceira coluna (commit) e avisa quando uma pasta
não existe mais no repositório.

**O que foi recusado e por quê.**
- `web-design-guidelines` da Vercel (a instalada com esse nome é a do ehmo, só texto): a cada uso, baixa as regras de uma URL no
  branch `main` e obedece ao que vier. Quem controla aquele arquivo controla o
  agente.
- `brainstorming` (superpowers): sobe um servidor local e tem telemetria.
- `git-workflow-and-versioning`: manda commitar sozinha e tira a versão da tag,
  o que contraria o CLAUDE.md (versão em três arquivos, commit só a pedido).
- O próprio `npx skills add`, que a `find-skills` manda usar com `-g -y`:
  instala sem perguntar, fora do projeto, e envia telemetria
  (`skills.sh/tele`). A busca é feita direto pela API do skills.sh
  (`/api/search?q=`), a mesma que o CLI usa, e a instalação só pelo
  `tools/skills.txt`.

**Como conferir uma skill (receita).**
1. Achar a origem: `curl "https://skills.sh/api/search?q=<termo>"` devolve
   repositório e instalações. O número de instalações não prova nada: há forks
   com centenas de milhares de instalações. Valem o mantenedor (organização
   oficial ou autor conhecido), as estrelas e o histórico do repositório.
2. Clonar numa pasta temporária, fora do projeto, e **não rodar nada** dela.
3. Ler o SKILL.md e todos os arquivos que vêm junto. Procurar: script que a
   skill manda rodar, instalação de pacote, URL de onde ela tira instruções,
   envio de dados (telemetria, webhook), pedido de token ou senha, "ignore as
   instruções", commit ou push automático, unicode invisível, base64 e
   comentário HTML com texto.
4. Anotar o que conflita com o projeto (DESIGN.md, fluxo de versão, repositório
   público) e as dependências de outras skills que não vêm junto.
5. Mostrar ao usuário nome, origem, para quê e o resultado. Só entra no
   `tools/skills.txt` o que ele aprovar, com commit fixo quando o autor é pessoa
   física ou coletânea aberta (`github/awesome-copilot`).
6. `tools/instalar-skills.sh --agora` e conferir o `ORIGEM.txt` de cada uma.
   Skill que sai da lista é apagada de `.claude/skills/` na instalação seguinte:
   tirar a linha basta para ela deixar de valer.

**Por que fixar o commit.** A skill é instrução que o agente segue. Se o
script puxasse sempre a versão mais recente de um autor individual, uma
mudança feita depois da conferência (por engano, por conta invadida ou por
má-fé) entraria sozinha, no próximo início de sessão. Com o commit fixo, a
atualização é uma decisão: ler o diff e trocar o commit.

**Prioridade.** Algumas skills contradizem o projeto: a de tema sugere
`ColorScheme.fromSeed`, a de arquitetura sugere outra estrutura de pastas e a
de planejamento grava `tasks/plan.md`. O CLAUDE.md diz que as regras do
projeto vêm antes, e a seção "Skills" de lá diz quando usar cada uma.

**Uma por função (20/10/2026, mesma sessão).** A primeira lista tinha 28
skills, e o usuário pediu que nenhuma se repetisse. Não havia nome repetido entre
projeto, usuário e plugins; a repetição era de função:

| Saiu | Por quê | Fica |
|---|---|---|
| 11 `remotion-*` avulsas | o `remotion-best-practices` já traz todas dentro dele, com os links entre elas (o README do Remotion diz que ele "engloba todas") | `remotion-best-practices` |
| `security-review` (awesome-copilot) | mesmo nome e função do `/security-review` nativo | `/security-review` |
| `code-review-and-quality` | mesma função do `/code-review` nativo | `/code-review` |
| `frontend-design` | direção visual, que o `ui-ux-pro-max` já cobre | `ui-ux-pro-max` |
| `flutter-theming-apps` | `ThemeData` e Material 3, que a `material-3` cobre com exemplos em Flutter mais completos | `material-3` |
| `dart-fix-runtime-errors` | depende de ferramentas MCP do Dart que o projeto não usa; a depuração já é da `diagnosing-bugs` | `diagnosing-bugs` |

Não são repetidas, porque se completam: `ios-design-guidelines` e
`ipados-design-guidelines` (aparelhos diferentes), `flutter-animating-apps`
(implementar) e `review-animations` (revisar), `tdd` (método) e
`flutter-add-widget-test` (como escrever no Flutter), `ui-ux-pro-max` (base) e
as de plataforma.

**Regra:** antes de incluir uma skill, conferir se outra da lista ou um comando
nativo do Claude Code já faz o mesmo. Duas skills para a mesma coisa dão
orientações diferentes, e o agente escolhe uma sem critério.

---

## 37. Card de tempo de serviço: "não consegui consultar" virava "não tem averbado"

**O que aconteceu (20/10/2026).** O SD Sousa Rios (matrícula 456012) reclamou
que o tempo averbado não aparecia mais na tela inicial. A API estava certa:
`listar_policial_iper.php` devolvia 5.993 dias (16 anos, 5 meses e 3 dias) em
menos de meio segundo, com a matrícula escrita de vários jeitos. O defeito
estava no card: **qualquer falha da consulta** (rede, demora de mais de 10 s,
HTTP diferente de 200, resposta que não é JSON, erro do banco, sessão sem
matrícula) caía num `catch` que devolvia **0 dias**. O card então mostrava só o
tempo de PM e escrevia no rodapé "sem tempo agregado do IPER", como se o
militar não tivesse averbado. A causa exata no aparelho dele ainda depende de
um print do card; o defeito de esconder a falha foi corrigido de qualquer forma.

**Como ficou (próxima versão do app).**
- `_buscarDiasAgregados` devolve `_ConsultaIper`: os dias, ou a falha com
  código. Códigos: `TS-IPER-REDE`, `TS-IPER-LENTO`, `TS-IPER-SSL`,
  `TS-IPER-SRV-nnn`, `TS-IPER-RESP`, `TS-IPER-API`, `TS-IPER-MATR`. O detalhe vai
  para o log (`[IPER] ...`).
- "Não tem averbado" continua sendo resposta normal: a API responde `code: 0`
  com "Nenhum dado encontrado" para quem não tem registro no IPER, e o card
  mostra "sem tempo agregado do IPER". Se a API mudar esse texto, o card passa a
  tratar como erro: o certo seria a API devolver `code: 1` com lista vazia.
- Na falha, o rodapé do card vira **uma linha só**, em vermelho: "Averbado
  indisponível · TS-IPER-REDE", com um botão de recarregar (alvo de 44 pt,
  dica "Tentar de novo"). O motivo por extenso fica no log e no leitor de tela.
  Uma primeira versão, com caixa de aviso e frase longa, foi recusada pelo
  usuário por ser grande demais: **aviso de falha dentro de card é curto**. A
  linha encolhe (`FittedBox`) em vez de quebrar, para o código não se partir.
- Testes em `test/widgets/card_tempo_servico_test.dart` (o card ganhou o
  parâmetro `cliente`, um `http.Client` falso nos testes). Três deles falhavam
  antes da correção. Conferido no simulador com o endereço do IPER trocado só
  na compilação de teste.

**Regra.** Valor numérico que vem da rede nunca cai para zero em silêncio:
"zero" e "não sei" são coisas diferentes para quem lê. O `test/widget_test.dart`
(contador de exemplo do Flutter, de 2023) falhava desde sempre e não tinha
relação com isso; foi apagado em 22/10/2026, e a suíte passou a ficar toda verde.

---

## 38. Primeiro acesso: o e-mail nunca era cadastrado ("Erro interno")

**O que aconteceu (20/10/2026).** Um militar (com Starlink) relatou que, no
Primeiro acesso, ao pedir o código do e-mail, recebia "Erro interno" e não
passava dali. A Starlink não tinha nada a ver. O `error_log` da pasta `sigrh/`
mostrava 93 vezes, desde 19/10, a mesma linha:
`SQLSTATE[22001]: value too long for type character varying(20)`.

**Causa.** A ação `enviar_codigo_email` grava em `public.sec_recuperacao` o tipo
`primeiro_acesso_email`, com **21** caracteres, e a coluna `tipo` é
`VARCHAR(20)`. Os outros tipos cabem (`primeiro_acesso` tem 15,
`primeiro_acesso_ok` tem 18), por isso o militar passava pelo CPF e pelas
perguntas e só travava no e-mail. **Todo** militar sem e-mail cadastrado caía
nisso. O `catch` geral escondia a causa atrás de "Erro interno".

**Correção (API, sem versão nova do app).** `TIPO_EMAIL` passou a
`primeiro_acesso_mail` (20 caracteres), e o log do `catch` agora diz a ação
(`primeiro_acesso.php (enviar_codigo_email): ...`). Reproduzido antes no
Postgres local: o mesmo INSERT com `VARCHAR(20)` falha com a mesma mensagem e
passa com o tipo novo. Backup em `/backups_api/primeiro_acesso.php.bak-20261020-v1`.

**Confirmado (21/10/2026):** o militar que relatou o problema concluiu o
Primeiro acesso normalmente depois da correção.

**Pendente.** O DDL da `sec_recuperacao` não está em `sql/`, então não se sabe o
tamanho da coluna `dados` (onde vai o e-mail). Se o erro continuar no log com
outra coluna, alargar no phpPgAdmin:
`ALTER TABLE public.sec_recuperacao ALTER COLUMN tipo TYPE VARCHAR(40), ALTER COLUMN dados TYPE TEXT;`
e guardar o DDL em `sql/`.

**Regras.**
- Valor gravado em coluna de tamanho fixo: conferir o tamanho da coluna antes
  (e guardar o DDL de toda tabela que a API usa em `sql/`).
- O teste com dados fictícios (modo vitrine, §33) respondia `primeiro_acesso.php`
  em memória e por isso não pegou o defeito. Fluxo que grava no banco precisa
  de um teste contra um Postgres com o mesmo esquema (§19).
- Ler o `error_log` de `sigrh/` depois de cada deploy e de tempos em tempos (§22).

---

## 39. Dados do militar ficavam velhos até sair e entrar de novo

**O que aconteceu (21/10/2026).** O militar da matrícula 453854 teve o nome de
guerra trocado no SIGRH (FELICIANO para F. JÚNIOR), e o app continuou mostrando o
antigo. A API já devolvia "F. JÚNIOR" (`buscapormatricula.php`, campo `qra`).

**Causa.** A ficha do militar (nome de guerra, posto, nome completo, foto,
data de incorporação, grupo, nível) só era buscada no login completo, com senha
ou biometria. A abertura automática (`Auth.tryAutoLogin`) usa a cópia guardada
no aparelho, e a sessão dura cerca de 24 horas. Qualquer mudança no SIGRH,
inclusive **promoção**, só aparecia depois de a sessão vencer ou de o militar
sair da conta e entrar de novo.

**Como ficou (próxima versão do app).**
- A abertura continua usando a cópia guardada (o app abre na hora) e, sem
  esperar, chama `Auth.atualizarPerfilEmSegundoPlano()` (`auth_or_home.dart`),
  que busca a ficha de novo e atualiza a tela e a cópia guardada.
- O login e a atualização usam o mesmo `_aplicarMilitar`, para nunca
  divergirem. A foto só é baixada de novo se o endereço mudou.
- Falha nunca derruba a sessão: fica a cópia guardada e o motivo vai para o log
  com código (`[PERFIL] PF-REDE`, `PF-LENTO`, `PF-VAZIO`, `PF-FOTO`, `PF-X-...`).
  Quando o log remoto existir (SouPM 2.2), esses códigos vão para ele.
- O `Auth` ganhou o parâmetro `dadosSql` (só para testes). Testes em
  `test/models/auth_perfil_test.dart`: nome de guerra novo, promoção, sem
  internet, SIGRH sem dados e sem sessão. Os dois primeiros falhavam antes da
  correção. Conferido no simulador (modo vitrine): na abertura, o log mostra
  `[PERFIL] ficha atualizada`.

**Enquanto a versão nova não chega:** quem teve dado trocado no SIGRH precisa
tocar em Sair e entrar de novo.

---

## 40. Brasão novo da PMRR (21/10/2026)

O usuário mandou o brasão novo (JPEG 1520×1600, fundo branco, "1944" na
faixa; o antigo dizia "1975"). O fundo branco de fora foi tirado com OpenCV
(`floodFill` a partir dos quatro cantos com `FLOODFILL_FIXED_RANGE`: sem ele, a
comparação ia de vizinho em vizinho e atravessava para o cinza e o verde do
escudo). Os brancos de dentro (faixa da bandeira, capacete) ficam, porque não
tocam a borda.

**Onde foi trocado.**
- **API (no ar na hora, sem versão do app):** `sigrh/certidoes/assets/brasao_pmrr.png`
  (cabeçalho e marca d'água das certidões, 380×400), `brasao_pmrr_pb.png` e
  `sigrh/img/brasao-pmrr.png` (todos os e-mails e a página do QR, 152×160).
  Backups em `/backups_api/*.bak-20261021-v1`. Leitor de e-mail que guarda
  imagem em cache (Gmail) pode mostrar o antigo por um tempo.
- **App (próxima versão):** `pmrrr.png` (marca d'água do PDF do contracheque),
  `logo_pmrr.png`, `pmrr.png` e o brasão pequeno dentro das montagens
  `rodape_marcas.png` (login), `entradacapa.png` (abertura) e `dti.jpeg`
  (rodapé da Início). Nas montagens, o antigo foi apagado com `cv2.inpaint`
  (fundo reconstruído) e o novo colado na mesma caixa.

**Fica de fora (não é arquivo nosso):** as artes dos cards dos comandantes e do
anúncio vêm do Firestore (`stores`, `appConfig/anuncio`) e trazem o brasão
desenhado nelas; trocar a arte é com quem as produz. A intranet tem as próprias
imagens.

---

## 41. A 2.1.4 e a 2.1.5 saíram sem a chave de Legislações e POPs

**O que aconteceu (21/10/2026).** Ao gerar a 2.1.6, o `env.json` não existia
nesta máquina. Conferindo o histórico: a chave da API de legislações saiu do
código em 15/10 (`f03f09e`) e passou a entrar só pelo
`--dart-define-from-file=env.json`, mas a 2.1.4 e a 2.1.5 foram geradas com
`flutter build ... --release` puro. O build passa sem o arquivo e só avisa no
log (`[LEGIS] ATENÇÃO`). Resultado: **Legislações e POPs não funcionavam nas
versões publicadas** (a API responde `401 Não autorizado` sem a chave).

**Como foi resolvido na 2.1.6.** `env.json` montado com a chave antiga, tirada
do histórico do git (decisão do usuário; ela já é pública desde `3522d09`).
Conferido antes de enviar: a API responde 200 com ela, e a chave está dentro
do `libapp.so` do AAB e do `App.framework` do iOS.

**Pendente.**
- Pedir uma chave nova a quem mantém `pm.rr.gov.br` e guardar o `env.json` no
  Google Drive ("Arquivos SouPMRR"), junto das chaves do Android.
- Fazer o build de release falhar quando faltar a chave (hoje só avisa).
- A correção definitiva continua a do §3: a API de legislações chamada pelo
  nosso backend, não pelo app.

**Regra.** Build de loja sempre com `--dart-define-from-file=env.json`, e
antes de enviar conferir que o arquivo existe e que a chave está no binário.

---

## 42. Aviso do SIGE: "Entre nas Escalas de Serviço" para quem já estava logado

**O que aconteceu (22/10/2026).** O desenvolvedor do SIGE abriu, pelo
TestFlight, o aviso de uma escala que existia e viu `AV-LOGIN`. A causa não
estava no servidor: o pedido nem saiu do aparelho. As escalas usam um login
próprio na intranet (o token do `EscalaService`), separado do login do
SouPMRR, e esse token só era criado ao abrir a tela de Escalas. Como Escalas e
SVI estavam bloqueadas no menu ("Em breve"), ninguém chegava lá, e a tela do
aviso não entrava sozinha.

**Como ficou (2.1.7).**
- Ao abrir o app (`MainShell`), se não há sessão da intranet, o app entra
  sozinho em segundo plano (`EscalaService.entrarEmSegundoPlano`).
- A entrada automática tenta primeiro a **senha da intranet guardada no
  cofre** do aparelho (`flutter_secure_storage`: Keychain/Keystore, nunca o
  SharedPreferences) e depois a senha do app. Uma tentativa de cada. Senha do
  app recusada pela intranet não é tentada de novo (guarda só o hash), para
  não bloquear a conta por tentativas.
- Se a intranet recusar as duas, a tela de Escalas e a tela do aviso **pedem a
  senha uma vez**; o login que dá certo guarda a senha no cofre. Verificação
  em duas etapas e troca de senha obrigatória levam à tela de Escalas, que já
  trata os dois casos (`AV-2FA`, `AV-MIGRAR`). Senha errada: `AV-SENHA`.
- A sessão guardada fica marcada com a matrícula: outro militar no mesmo
  aparelho não herda a sessão nem a senha.
- Escalas e SVI liberados no menu para o teste com o SIGE
  (`grid_menu.dart`, `_emDesenvolvimento` vazio).

**Regra.** Tela que depende de outro sistema não pode assumir que a sessão
dele existe: confere, tenta entrar sozinha e só então pergunta ao militar. E
antes de culpar o servidor, ver se o pedido chegou a sair do aparelho.

---

## 43. O `conexao.php` do servidor define `$senha`: variável do pedido precisa de outro nome

**O que aconteceu (22/10/2026).** O `app_config.php` novo lia a senha do
pedido em `$senha` e só depois fazia `require_once('../conexao.php')`. O
`conexao.php` de produção define `$host`, `$usuario`, `$senha` e `$banco`, e
sobrescreveu a senha do pedido pela do banco. Resultado: todo pedido, até o
público, saía com `"sessao":"invalida"`. Nada vazou (a senha do banco só era
comparada, nunca devolvida), mas a função não funcionava. No teste local não
apareceu porque o `conexao.php` falso só criava o `$conexaoPdo`.

**O que fazer.** Em endpoint novo, as variáveis do pedido têm nome próprio
(`$pedMatricula`, `$pedSenha`) ou são lidas depois do `require`. E o
`conexao.php` falso dos testes locais define as mesmas variáveis do de
produção (`$host`, `$usuario`, `$senha`, `$banco`), só com valores de teste.

---

## 44. Contracheque não é da DRH, e a pasta "documentos" dá 403 no servidor

**O contracheque (22/10/2026).** A primeira versão do PDF montado na API
(fase 3b) usava o papel timbrado das certidões, com "DIRETORIA DE RECURSOS
HUMANOS - PMRR" no cabeçalho e no rodapé, e as mensagens de erro diziam
"Procure a Diretoria de Recursos Humanos". O usuário recusou: **o contracheque
não tem relação com a DRH**. Ficou o papel próprio (`ContrachequePapel`, em
`sigrh/doc/contracheque_pdf_classe.php`): brasão, "GOVERNO DO ESTADO DE
RORAIMA", "POLÍCIA MILITAR DO ESTADO DE RORAIMA", filete duplo e rodapé
"Polícia Militar do Estado de Roraima · Documento emitido eletronicamente pelo
SouPMRR". As mensagens dizem "Procure a seção responsável pela folha de
pagamento". O usuário pediu também o **QR Code**, que leva à conferência
pública (`sigrh/doc/conferir.php`: situação, mês, folha, nome com o meio
abreviado, matrícula parcial e os totais; nunca rubricas, CPF nem conta).

**A pasta.** A conferência foi criada em `sigrh/documentos/` e respondia 403
a qualquer pedido, até a arquivo que não existe. As permissões estavam certas
e nenhum `.htaccess` nosso bloqueava: é uma regra do servidor pelo nome
`documentos`. `doc/`, `conferencia/` e `contracheque/` passam (404 para arquivo
inexistente). A pasta virou `sigrh/doc/`, e o endereço do QR
(`https://pmrr.online/flutter/sigrh/doc/conferir.php`) **nunca pode mudar**,
como o `verificar.php` das certidões.

**Regras.**
- Documento novo: conferir com o usuário de que unidade ele é antes de copiar
  o papel timbrado de outro documento.
- Pasta nova na API: antes de subir, testar o nome com um arquivo inexistente
  (`curl -o /dev/null -w "%{http_code}"`). 404 é o esperado; 403 quer dizer
  que o servidor bloqueia aquele nome.
- **Arquivo de inclusão se protege medindo, não lendo o `.htaccess`.** Os que
  só existem para o `require_once` (conexão, bibliotecas) respondem **200
  vazio** sem regra nenhuma, porque o PHP executa e não imprime — e passariam
  a ser servidos como texto, com a senha do banco dentro, se a versão do PHP
  no servidor sair torta. A regra está no `.htaccess` da API (a lista de nomes
  fica lá, fora deste repositório, que é público). Depois de publicar, medir:
  cada um tem de dar **403**, e um arquivo inexistente na mesma pasta tem de
  dar **404** — se tudo der 403, é o nome da pasta bloqueando, não a regra.
  Conferido assim em 27/10/2026.
- **500 não é proteção.** 403 é o servidor recusando; **500 quer dizer que o
  PHP executou e morreu**, em geral num `require` que não resolve naquele
  contexto. O arquivo continua alcançável por fora do roteador, e basta uma
  mudança que faça o include resolver para ele rodar sem passar pela checagem
  de acesso. Achado pela sessão do painel em 27/10/2026, num arquivo dele.


## 45. `pbcopy` sem locale corrompeu 73 textos em produção (Mac Roman)

**O sintoma.** O menu do app mostrava `Certidões` e `Plano de férias`. O mesmo
em descrições, perguntas do FAQ, assuntos da ajuda e dentro do JSON de
`soupm_config` (`Esta função não está disponível` virou
`Esta fun√ß√£o n√£o est√° dispon√≠vel`).

**O que eu checei primeiro e estava errado.** Suspeitei do `conexao.php` sem
`client_encoding`. Uma consulta desfez isso em um passo:

```sql
SELECT current_setting('client_encoding'), pg_encoding_to_char(encoding)
  FROM pg_database WHERE datname = current_database();
```

Os dois voltaram `UTF8`. Conexão e banco estavam certos; o estrago era no
**dado gravado**.

**A causa.** O SQL foi para o phpPgAdmin pela área de transferência, e o
`pbcopy` do macOS, **sem `LANG`/`LC_CTYPE` de UTF-8, lê a entrada como Mac
Roman**. O byte `C3` vira `√`, o `B5` vira `µ`, e `õ` (`C3 B5`) chega ao banco
como `√µ`. O shell das ferramentas não tem locale (`LANG` vazio), então é o
padrão aqui.

A armadilha: `pbcopy | pbpaste` **parece correto**, porque os dois erram do
mesmo jeito e o round-trip volta os bytes originais. O que está errado é o
conteúdo Unicode da área de transferência, que é o que o navegador cola.
Conferir assim não serve; conferir é olhar o texto já colado na caixa.

**A regra.** Toda cópia para colar em formulário leva locale:

```bash
LC_CTYPE=UTF-8 pbcopy < arquivo.sql
```

E, antes de clicar em Executar, **ampliar a caixa de texto e ler uma linha com
acento**. Foi isso que pegou o erro antes de ele virar UPDATE.

**O conserto.** Postgres 13 não tem `MACROMAN` em `convert_from`, então não dá
para desfazer com encoding. O caminho foi gerar as 19 trocas a partir dos
próprios arquivos-fonte (`ch.encode('utf-8').decode('mac_roman')` em Python) e
aplicar `replace()` encadeado. Em coluna `jsonb`, o mesmo encadeado sobre
`valor::text`, voltando para `::jsonb`: as trocas só mexem em caractere
não-ASCII, nunca em aspas ou chaves, então o JSON continua válido.

**Duas lições de método.**
- A varredura de corrupção precisa incluir `jsonb`. A primeira passou só em
  `character varying` e `text` e deu "zero" com 2 registros ainda quebrados.
- Antes de qualquer UPDATE assim, rodar o mesmo encadeado como `SELECT` com
  `length()` antes e depois (`Certid√µes` 10 → `Certidões` 9). Custa uma ida e
  prova a correção inteira.

## 46. `SECURITY DEFINER` criado pelo phpPgAdmin aponta para quem lê menos

**O sintoma.** Na 2.2, a área **Gestão sumiu do menu para todo mundo** —
ninguém veria o Mapa da Força. O app dizia `isSuperUser: true` no log, e o
servidor dizia que não. Nenhum erro em lugar nenhum.

**A causa.** Onze funções `soupm_*` nasceram `SECURITY DEFINER`. Isso faz a
função rodar com os privilégios do **dono**. Como todo SQL deste projeto é
rodado pelo phpPgAdmin, o dono ficou sendo a conta do cPanel — que **não lê** `public.vw_users_unidade_comando_groups`, nem `qra`, nem
`intranet`.

Ou seja: a elevação de privilégio apontava para um usuário com **menos**
acesso que o chamador. O `SECURITY DEFINER` foi escrito pensando que o dono
seria um usuário privilegiado; na prática, quem cria é quem roda o script.

**Por que ninguém viu.** A função terminava em

```sql
EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'soupm_e_gestor(%): %', p_matricula, SQLERRM;
    RETURN false;
```

`RAISE WARNING` vai para o log do Postgres, que ninguém lê. Para quem usava o
app, "não consegui consultar" virou "não é gestor" — exatamente o erro do §27
e do §37, agora numa pergunta de permissão. Fechar por segurança está certo;
o silêncio não.

**A correção.** As nove funções que leem dados de fora do nosso domínio
passaram a `SECURITY INVOKER`: rodam com os privilégios de quem chama. Medido
antes de trocar: o usuário de banco da API e o do painel têm SELECT nas
quatro fontes; só a conta do cPanel não tem. Continuam `DEFINER` as duas em que a elevação é o objetivo —
`soupm_cron_log`, que deixa a API chamar a limpeza sem ter DELETE, e
`soupm_mais_usados_para`.

**Regras.**
- `SECURITY DEFINER` só quando a elevação é o objetivo, e aí o comentário diz
  **quem precisa ser o dono**. Se o dono for quem rodou o script, não use.
- Depois de rodar SQL em produção pelo phpPgAdmin, conferir o dono:
  `SELECT proname, pg_get_userbyid(proowner), prosecdef FROM pg_proc ...`.
- Corrigir no banco não basta: o `.sql` é a fonte de verdade, e re-rodar o
  arquivo devolve o defeito. Corrigir nos dois, e no comentário também — o
  comentário antigo estava ensinando o erro.

**Um irmão do mesmo dia.** No mesmo lugar, `WHERE matricula::text = $1`
comparava a matrícula como texto. A coluna da view é **integer**, e o militar
digita a matrícula como quiser no login: quem usa zero à esquerda nunca casa.
O `buscapormatricula.php` escapa porque deixa o Postgres converter o texto
para número. Agora a comparação normaliza os dois lados
(`ltrim(..., chr(48))`). `chr(48)` e não `'0'`: essas comparações moram dentro
de strings do `EXECUTE`, e a aspa simples fecharia a string antes da hora.

A sessão do painel mediu o banco antes de corrigir o lado dela e achou a
frase que fecha o assunto: **nenhuma matrícula é guardada com zero à
esquerda** — 0 de 581 vínculos em `intranet.usuarios_perfis` e 0 de 3.878
contas em `qra.sec_users`. O banco está limpo; o problema é só o que a pessoa
digita. Por isso a normalização tem de estar em **quem recebe o que foi
digitado** (login do app, login do painel), não só em quem consulta — senão
alguém é aceito pela senha e recusado pelo perfil, sem nada que possa fazer.

**O mesmo zero à esquerda, agora no CPF, e com uma agravante (05/11/2026).**
Um militar relatou *"CPF não localizado no cadastro da PMRR. Procure o DTI"* no
Primeiro acesso. O CPF dele começa com dois zeros; ele digitou sem eles, e a
máscara do aplicativo empurrou tudo para a esquerda, completando com zeros no
fim. O número que chegou ao servidor eram os mesmos dígitos **rodados**.

A agravante é o que torna este caso diferente do da matrícula: **os dois
números eram CPFs matematicamente válidos**. O dígito verificador não denuncia
uma rotação quando ela também fecha, então nem o app, nem o cadastro, nem o
servidor tinham como perceber. A pessoa lê que não está no cadastro da sua
própria corporação.

A dimensão: **1.124 dos 3.863 militares com login têm CPF começando em zero**,
e **339 deles não tinham e-mail confirmado** — para esses, o Primeiro acesso
era o único caminho, e ele falhava ao primeiro deslize de digitação, sem
alternativa nenhuma depois. (339 é o teto, não o número de bloqueados: quem
digitou com os zeros entrava normalmente. Mas é o grupo que ficava sem saída
quando errava.)

A correção, no servidor e sem versão nova do app: quando a busca exata falha e
o digitado termina em zero, tentar também com os zeros recolocados à esquerda —
**só** se a variante for um CPF válido e achar **exatamente um** militar.
Medido antes de escrever: existe um par de militares cujos CPFs são rotação um
do outro. Para esse par a busca exata acha os dois, então a alternativa nunca
roda — mas a trava do "exatamente um" fica, porque o cadastro muda e um
`LIMIT 1` ali escolheria a pessoa errada **em silêncio** (§52).

**A regra que fica:** "não existe zero à esquerda em número" vale para
matrícula e para CPF, e quem recebe o que a pessoa digitou tem de normalizar
pelos dois lados. E, quando o dado tem dígito verificador, não confie nele para
pegar erro de posição: o DV valida o conjunto, não a ordem.

**Dois erros meus no mesmo diagnóstico, os dois do §52.**

O primeiro: consultei se o e-mail dele estava confirmado usando um critério que
**inventei** (`activation_code` nulo ou vazio) em vez do que o código usa (um
valor sentinela específico). A resposta veio "confirmado", e com ela orientei o
usuário a mandar o militar usar "Esqueci minha senha" — que teria recusado.
Medir a fonte certa com o critério errado é tão ruim quanto medir a fonte
errada, e soa igualmente convincente.

O segundo: ao testar a função de validação, reescrevi o `preg_match` com aspas
**duplas** no PHP, onde `\1` é escape octal e não retrovisor de regex. O teste
passou a dizer que `00000000000` era um CPF válido. O código real usa aspas
simples e está correto — **o defeito era do meu instrumento** (§53), e ele
mentiu a favor de uma conclusão alarmante. Reescrevi o teste copiando a função
do arquivo, em vez de redigitá-la.

---

## 47. Mudar tabelas de esquema sem tirar o app do ar

**O pedido (24/10/2026).** Tudo do SouPM sai de `public` e vai para um
esquema próprio, `soupm`, com o app da loja e o painel em uso.

**Como foi feito sem janela.** Primeiro o código deixou de citar o esquema:
o `conexao.php` ganhou `SET search_path TO soupm, public`, e o PHP passou a
escrever `soupm_x` em vez de `public.soupm_x`. Com isso, o mesmo arquivo acha
a tabela em `public` antes da mudança e em `soupm` depois. Só então o banco
mudou, numa transação só.

**O que o teste local pegou antes de produção** (Postgres local com tabela,
função `SECURITY DEFINER`, função SQL chamando outra e gatilho):
- `ALTER TABLE ... SET SCHEMA` leva junto índices, sequências de coluna e
  permissões, mas **não reescreve o corpo das funções**. Uma função com
  `search_path = public` ou que cita `public.soupm_x` quebra na hora. Por isso
  as funções foram recriadas a partir de `pg_get_functiondef`, na mesma
  transação que move as tabelas. Rodar os dois scripts separados deixaria o
  app quebrado entre um e outro.
- `pg_get_triggerdef` escreve o nome da função **sem o esquema** quando ela
  está no `search_path`. Trocar texto por `public.` não acha nada; o gatilho
  continua preso à função velha e o `DROP FUNCTION` falha (o que, sem
  `CASCADE`, desfez tudo, como devia).
- A função nova nasce com os privilégios padrão do esquema, que davam
  `EXECUTE` a mais um usuário numa função `SECURITY DEFINER`. A permissão foi
  copiada da função velha (`aclexplode(proacl)`), depois de tirar as padrão.
- `to_regprocedure` não aceita nome de argumento; para achar a função nova,
  comparar `proargtypes`.

**Regras.**
- Script de banco que mexe em várias peças roda numa transação e é testado
  antes num Postgres local com as mesmas peças.
- Conferência de "rodou ou não" se faz consultando o banco por nome, não
  pela memória de uma sessão nem por página aberta: uma leitura antiga dizia
  que três SQL não tinham rodado, e tinham.
- Daqui em diante, SQL novo cria em `soupm.`.


## 48. Duas quebras que só apareciam usando o app

**Android 16 fechava o app a cada captura de tela (24/10/2026).** O pacote
`screenshot_recording_detector` (1.9.0) observa a galeria e, a cada imagem
nova, consulta `content://media/external`, que o Android 16 passou a recusar
("is hidden API"). A exceção sobe na thread principal e o app fecha. Foi
achado por acaso: a captura do emulador disparou o detector. No Android o app
já ignorava os eventos (a proteção lá é o `FLAG_SECURE`), então o detector
passou a ligar só no iOS. **Regra:** plugin que roda em segundo plano se testa
na versão mais nova do Android antes de cada envio, e o que não serve à
plataforma não é ligado nela.

**A barra de abas quebrava a cada troca (faixa amarela).** A largura da aba
anima com uma curva que passa do fim e volta (o "quique"). O
`AnimatedContainer` aplicava a mesma curva à sombra, que ia de "nada" a
"sombra": passando do fim, o raio de desfoque ficava negativo e o build da
aba falhava. **Regra:** com curva que passa do fim (`easeOutBack`, `Cubic`
com y > 1), os dois estados animados precisam ter as mesmas peças (sombra,
degradê), mudando só a cor ou a opacidade.

**"Entrei e apareceu SD STIVES".** Era a compilação do modo vitrine no
simulador: nela, qualquer login entra como o militar fictício. Para testar com
conta real: `flutter build ios --simulator --debug --dart-define-from-file=env.json`
sem `VITRINE`, e desinstalar antes, porque a sessão da vitrine fica guardada.

## 49. Envio da 2.2.0 à App Store (26/10/2026): quatro armadilhas

- **Número de build repetido.** O envio pelo Xcode com
  `manageAppVersionAndBuildNumber` desligado foi recusado: "the bundle
  version must be higher than the previously uploaded version: '3'". Um
  envio anterior pelo Organizer tinha renumerado o mesmo 2.2.0 para 3. O
  certo é deixar o Xcode numerar (ligado) e conferir na TestFlight
  ("Uploads de compilações") qual build é o novo, pela hora. Para enviar sem
  abrir o Organizer: `xcodebuild -exportArchive -archivePath
  build/ios/archive/Runner.xcarchive -exportOptionsPlist <plist com
  destination=upload> -allowProvisioningUpdates`. Ele usa a conta já logada
  no Xcode.
- **Versão "2.2" × "2.2.0".** A versão criada na App Store Connect se chamava
  "2.2". Ela foi trocada para "2.2.0", igual ao `CFBundleShortVersionString`
  do build, antes de escolher a compilação.
- **Espaço de capturas recolhido muda de lugar.** Depois de "Remover tudo", o
  espaço opcional se recolhe e os campos de arquivo da página mudam de ordem.
  As capturas de 6,9" acabaram no espaço obrigatório de 6,3", e a Apple
  respondeu "dimensões inválidas". Depois de esvaziar, abrir o espaço de novo
  e procurar o campo de arquivo outra vez. No fim, conferir que cada espaço
  diz "6 de 10" e nenhum diz "Usando ativos existentes".
- **Classificação etária com perguntas novas.** "Adicionar para revisão"
  ficou bloqueado até responder duas perguntas novas sobre redes sociais
  (respondidas "Não": o app não tem rede social). A classificação continuou
  4+. Também bloqueia enquanto as capturas ainda estão sendo processadas:
  esperar alguns segundos e tentar de novo.

---

## 50. O comentário que escrevi virou o motivo pelo qual "não dá para fazer"

**O que aconteceu (27/10/2026).** O usuário disse que o SIGRH tem as funções
de comando (comandante de Cia, de batalhão). Os dois planos diziam o
contrário, com a mesma frase: *"o SIGRH ainda não tem a tabela de função, a
intranet deixou com o DBA"*. A sessão do painel foi ao catálogo do banco de
produção. **Tem.** `recursoshumanos.policial_lotacao` traz, pela lotação ativa,
`fk_tipo_func_cod` (a função) e `fk_subu_cod` (a subunidade). **O catálogo
de nomes ficou medido só depois:** das três chaves estrangeiras declaradas
na tabela, nenhuma aponta para `cad.funcao` — `fk_func_serv_cod` vai para
`escalaservico.funcoes_servico`, `fk_subu_cod` para `subunidades` e
`fk_poli_mili_matricula` para `policial_militar`. O `fk_tipo_func_cod` não
tem chave declarada, e o nome casa com `escalaservico.tipo_funcao`.

**De onde saiu a frase.** Do fim da minha própria `soupm_regra_vale`:

```sql
RETURN NULL;  -- funcao_sigrh, lotacao, quadro: sem fonte no banco ainda
```

"Sem fonte" ali queria dizer apenas **"esta função não implementa"**. Virou
"não existe fonte", subiu para o cabeçalho do arquivo com um motivo inventado
(o DBA), e de lá para o `SOUPM_2_2.md`, onde passou a justificar **não fazer**
a sincronia que o usuário queria desde o começo: entrou como comandante no
SIGRH, vira gestor no app, sem ninguém cadastrar matrícula.

É o §27 e o §37 outra vez, na camada de cima: lá, "não consegui consultar"
foi impresso como "não existe"; aqui, **"não implementei" foi documentado
como "não dá para implementar"**. Nos dois casos o custo é o mesmo: alguém
decide com base numa afirmação que ninguém mediu.

**O que fazer.**
- Comentário de código diz **o que o código faz**, não o que o mundo é. "Esta
  função não trata X" é verificável lendo logo abaixo; "o banco não tem X" é
  uma afirmação sobre o banco, e afirmação sobre o banco se mede no banco.
- Quando um plano disser "não dá por causa de Y", **procurar quem mediu Y**.
  Se a origem for um comentário, uma conversa ou outro plano, ainda não foi
  medido.
- Corrigir no **arquivo de origem** também, não só no plano (§46: o
  comentário antigo estava ensinando o erro).

**E o mesmo erro aconteceu DENTRO da correção, uma hora depois.** Ao
corrigir a afirmação falsa, escrevi uma consulta de medição que juntava
`cad.funcao.func_id` com `policial_lotacao.fk_tipo_func_cod`. Nunca olhei as
chaves estrangeiras: deduzi o join pelos nomes. A sessão do painel foi ver, e
**nenhuma das três chaves declaradas aponta para `cad.funcao`**. Aquele join
não daria erro — junta id com id e devolveria **nomes plausíveis e errados**,
o pior resultado possível, porque ninguém questiona o que vem bonito. Pior:
a consulta ia para o usuário rodar no phpPgAdmin, onde falharia antes disso
com `permission denied` (§46), e o erro pareceria confirmar justamente o
engano que eu estava desfazendo.

Então a regra tem um segundo tempo: **a correção de uma afirmação não medida
não pode carregar outra afirmação não medida**. Ao desfazer um engano, o
impulso é entregar logo o caminho da solução, e é aí que entra o palpite
seguinte. Join se confere no catálogo (`pg_constraint`, ou o painel do
banco), não no nome das colunas — nome de coluna é intenção de quem
escreveu, não vínculo declarado. E consulta entregue a alguém rodar é
conferida também por **quem pode rodá-la**: num banco com esquema fechado,
"quem lê o quê" faz parte da consulta.

**E o contrário também vale.** Achar a tabela não é achar o dado: a medição
do conteúdo (quantos militares em cada função) ficou pendente, porque a conta
do cPanel não lê `recursoshumanos` (§46 de novo). Tabela cheia de colunas
pode estar vazia de cadastro — o grupo "Comandantes BPM / CIPM" do SIGRH tem
**3 militares**, e ninguém usa.

**A medição saiu no mesmo dia, pelo painel** (quem lê `recursoshumanos` é o
usuário de banco da API, não a conta do cPanel), e confirmou a regra nos dois
sentidos ao mesmo tempo: dos dois catálogos ligados à lotação, um é mantido
(`funcoes_servico`: *Comandante Geral* com exatamente **1**, que é um número
que só fecha se alguém mantém) e o outro é inútil (`tipo_funcao`: só
*Administrativo* e *Operacional*). No meio do catálogo bom há situações
passando por função (*Agregado*, *Falecido*, *Incapaz*).

**E a terceira vez, que fecha o padrão (28/10).** Ao montar a escada de
níveis, o nível 1 do SIGRH, chamado **"Administrador"**, foi para o degrau de
Comando pelo nome. Listados os 16: é a equipe do DTI — coronel, capitão, dois
soldados, três subtenentes. Não é comando nenhum. Três cadastros em dois dias
com o mesmo vício: a função 17 ("Chefe / Diretor") cobrindo comandantes e
militares na reserva, a função 54 ("Comandante de Companhia") num
subcomandante, e agora o "Administrador" que é a equipe de TI. A formulação
que a sessão do painel deu, e que é a melhor das três: **o nome de um
cadastro é a intenção de quem o criou, não o conteúdo que ele acumulou.**

**O achado que vale para qualquer regra por id:** *Comandante de Companhia*
tem **dois códigos**, 54 e 42, e o mesmo acontece em mais três funções. Uma
regra cadastrada por id pega metade das pessoas e **não dá erro nenhum** —
seis comandantes perderiam o acesso e ninguém ligaria os pontos. Catálogo de
sistema antigo acumula sinônimo por id; antes de escrever regra sobre um,
contar quantos ids respondem ao **mesmo nome**. A medição inteira, com as
contagens e a terceira fonte que apareceu (a subunidade chamada "Cmt
Geral"), está no `docs/MEDICAO_NIVEIS_SIGRH.md`.

**Achado do mesmo dia, no mesmo arquivo.** Os cinco níveis nascem **sem
nenhuma regra**. Ligar `niveis.ligado` hoje poria todo mundo no primeiro
degrau: ninguém seria gestor e a área Gestão sumiria do menu **para todos**.
O interruptor já exigia "cadastrar as regras no painel", mas sem dizer o que
acontece se alguém pular isso. Interruptor que estraga a tela quando ligado
cedo demais precisa dizer **o estrago**, não só a precondição.

**Como o episódio terminou, e é a parte mais útil.** Desbloqueada a
pergunta, a medição percorreu três fontes no mesmo dia e a resposta não foi
nenhuma das duas primeiras:

| Fonte | O que pareceu | O que a medição disse |
|---|---|---|
| `tipo_funcao` (função de lotação) | o nome promete | só *Administrativo* e *Operacional*: grosso demais |
| `funcoes_servico` (função de serviço) | **parecia certa**: *Comandante Geral* com exatamente 1 | **não serve**: ver abaixo |
| **subunidade de lotação** | ninguém tinha olhado | **é a fonte**: efetivo 1, com o cargo no nome do lugar |

A função de serviço reprovou por um detalhe que só apareceu ao listar
**quem** está em cada código, em vez de contar quantos: entre os 140 de
*Chefe / Diretor* há **7 militares lotados na subunidade `Cmt`** —
comandantes cadastrados como "Chefe / Diretor". Uma regra sobre a função
"Comandante de Companhia" não erraria: ela **não acharia** esses sete, sem
erro nenhum, e sete comandantes ficariam sem acesso. É o §37 deslocado para
a escolha da fonte — a contagem fecha, o campo responde, e o que falta não
aparece em lugar nenhum.

**A regra que fica.** Contagem valida a existência de um cadastro; só a
lista nominal valida que ele serve para decidir. Antes de pendurar permissão
num campo, listar quem está nele e cruzar com **outra fonte que diga a mesma
coisa** — aqui, a lotação dizia "comandante" de quem a função dizia "chefe".
Duas fontes que discordam é informação; uma fonte sozinha que fecha a conta
não é.

**Um fecho que o §50 ganhou de volta, no mesmo dia.** A regra escrita acima
("contagem valida existência; só a lista nominal valida uso") foi aplicada por
quem a leu, e evitou a repetição exata do erro: ao estudar a lotação como
fonte, a hipótese era "subunidade de cargo tem efetivo 1", confirmada em três
amostras (`Cmt` no 1º BPM, `Cmt Geral`, `Cmt CPC`). Em vez de escrever a lista
a partir das que confirmavam, contaram-se **todas** — e `S Cmt Geral` tem
**10 militares, um deles soldado**, `Chefia DTI` tem 5, `Coord. Ens. Pol.` tem
10. Em chefia e gabinete a subunidade é a equipe inteira. A regra ingênua teria
dado Alto Comando a um soldado do gabinete do Subcomandante.

**A lição que isso acrescenta:** três amostras que confirmam não são medição,
são a hipótese se olhando no espelho. Medir é contar **o conjunto todo**,
inclusive onde se espera que a hipótese falhe — e o barato aqui era justamente
isso, uma contagem por grupo em vez de três consultas pontuais.

---

**A quarta vez, e agora o comentário contradizia o usuário (05/11/2026).** O
usuário pediu que o militar fosse avisado da escala **no fechamento**, não ao
ser lançado, porque na montagem tudo ainda muda. O comentário que eu havia
escrito dizia o oposto, com a autoridade de uma medição:

> *"NÃO condicionar a `escala.fechada` (…) Esperar o fechamento seria nunca
> avisar ninguém."*

A medição citada era verdadeira; a conclusão não vinha dela. Eu havia medido
**quando o lançamento acontece** — na montagem, obviamente, é lá que se lança —
e escrevi uma frase sobre **a escala ser fechada depois**, que eu nunca medi.
São 463 fechamentos em 73 escalas. E o pior: a função vizinha, **no mesmo
arquivo**, já usava a regra certa e a justificava com os números certos. Duas
regras opostas conviveram ali um dia inteiro.

O custo medido do engano: em 36 horas, **179 "Você foi escalado" contra 66
"Você saiu da escala"** para 156 militares; 75 deles (48%) receberam mais de um
aviso e um recebeu **onze**.

**O que isso acrescenta ao §50:** quando o usuário pede algo e a resposta é
"não dá", o primeiro lugar a procurar é **o próprio código**, não o mundo. Se a
justificativa está num comentário meu, ela não foi medida por ninguém — e um
comentário que afirma algo sobre o mundo tem a mesma fragilidade de uma
conversa, com a aparência de um fato verificado. Vale também a conferência
barata que eu não fiz: **duas funções do mesmo arquivo que tratam o mesmo
estado têm de concordar**, e discordância entre vizinhas é mais fácil de ver
que erro de lógica.

**E o fecho que vale para qualquer "então é só mudar o gatilho":** o pedido era
mover o aviso para o fechamento, e a medição mostrou que *fechar* também não
significa o que parece — é a ferramenta de trabalho de quem monta (463 FECHOU e
408 REABRIU, nenhuma escala fechada menos de 5 vezes, uma 18 vezes, 48% das
reaberturas depois de 2 h). Trocar um gatilho por outro sem medir o segundo é
repetir o erro com a cara de correção. O que funcionou foi parar de procurar o
instante certo e **comparar estados**: avisar quem ainda não sabe, uma vez,
derivando essa resposta do histórico que o sistema já grava — sem tabela de
marca para dessincronizar, e idempotente por construção.

### A quinta vez, e dentro do próprio vigia (06/11/2026)

O `conferir_mudancas.sh` existe para pegar quando o nosso código sai de dentro
do Operar. Ele carregava **dois fatos digitados por mim**, e por isso errava
calado sobre si mesmo:

| O que ele dizia | O que era |
|---|---|
| uma checagem presa ao literal `campo-1.1.57-dti` | acusava **FALTA em toda subida desde a .57**, 16 versões seguidas |
| `verc()` imprimindo `[SECAO 2]`, com o comentário acima afirmando que os dois arquivos estão na seção 2 | medido nos quatro pacotes (r14, r15, r17, r18): o `entrar_pc.js` **não está em manifesto nenhum** e pacote nenhum o traz |

O segundo custa decisão, não estética: aquele rótulo é o que diz a quem vem
depois se mexer naquele arquivo é **de graça ou frágil**. Errado nas duas
direções — fez o `entrar_pc.js` parecer frágil, o que desencoraja a correção;
e, invertido, faria um arquivo que o pacote troca parecer seguro.

**O que isto acrescenta ao §50:** o instrumento criado para impedir que
comentário meu virasse fato era, ele mesmo, feito de comentário meu. Vigia não
se escreve com afirmação: a seção passou a ser **lida** do manifesto do pacote
mais novo, e a versão do cache passou a ser **comparada** entre os três arquivos
que têm de concordar. Nenhuma das duas pode mais ser digitada.

**E o sinal que eu tinha e ignorei:** uma checagem que responde FALTA há 16
versões não é uma checagem, é ruído que a gente aprende a pular. Alarme que
nunca apaga treina quem o lê a não ler — e no dia em que ele estiver certo,
ninguém vai olhar. Quando um vigia acusa algo, a primeira pergunta é *desde
quando ele acusa isso*.

---

## 51. "Acho que é falso positivo": era um crash real, em 156 aparelhos

**O que aconteceu (28/10/2026).** O usuário relatou que, ao fechar o app no
iPhone, o iOS mostrava "SouPMRR falhou", e disse achar que era falso
positivo. Eu também achei, e tinha argumentos: fechar arrastando para cima é
`SIGKILL`; nada nosso roda ao encerrar (o ciclo de vida só trata `paused` e
`resumed`, e o `AppDelegate` não tem `applicationWillTerminate`); o
`screenshot_recording_detector`, que já nos derrubou no Android (§48), remove
os observadores corretamente; e **três fechamentos diferentes no simulador
não geraram relatório nenhum**.

Quatro negativas. E a conclusão estava errada.

**O relatório tinha o culpado com nome.** O usuário compartilhou pelo
TestFlight; o App Store Connect só oferece "Abrir em Xcode", e lá estava:

```
-[__NSCFString setStreamHandler:]: unrecognized selector sent to instance

main → UIApplicationMain → -[UIWindow dealloc]
     → -[FlutterViewController dealloc] → -[FlutterEngine dealloc]
     → -[FLTFirebaseFirestorePlugin cleanupEventListeners]
```

**O defeito cabe em duas linhas do `cloud_firestore` 5.6.1:**

```objc
NSMutableDictionary<NSString *, FlutterEventChannel *> *_eventChannels;
...
for (FlutterEventChannel *channel in self->_eventChannels) {
    [channel setStreamHandler:nil];
}
```

Percorrer um `NSDictionary` com `for...in` entrega as **chaves**. A variável
está *declarada* como `FlutterEventChannel *` mas carrega uma `NSString`, e o
compilador não reclama porque a enumeração rápida é tipada como `id`. O laço
seguinte, o dos `_streamHandlers`, tinha o mesmo defeito e seria o próximo
crash. A 5.6.12 corrigiu os dois com `.allValues`, **dentro da nossa própria
restrição `^5.6.0`** — bastou subir o piso.

**A escala, que é o que dói:** o Xcode mostra **156 aparelhos** no mesmo
crash, **54% deles na 2.1.6**. Não era da 2.2, nem de hoje. Estava lá havia
meses, e ninguém tinha aberto o relatório.

**As lições, em ordem de valor.**

- **Quatro negativas não somam uma prova.** Cada uma era verdadeira e nenhuma
  cobria o caso: eu procurei o crash onde eu escrevo código e onde eu consigo
  rodar, e ele estava num plugin, no aparelho. "Não achei" é um resultado
  sobre onde procurei, não sobre o que existe (§27 e §37, agora virados
  contra a minha própria investigação).
- **O §16 vale também quando quem desconfia do crash somos nós.** Lá a regra
  nasceu de confiar numa hipótese contra o log da Apple; aqui o usuário
  sugeriu a hipótese tranquilizadora e eu concordei. Hipótese que alivia
  merece mais medição, não menos.
- **O simulador não substitui o aparelho para o que acontece no encerramento.**
  Três caminhos de fechamento, nenhum relatório — e o crash existia. É o §1
  outra vez ("o simulador não roda release"), por outra porta: ele também não
  reproduz a destruição da engine como o iOS real.
- **Relatório de crash não lido é defeito guardado.** 156 aparelhos durante
  meses, à espera de alguém abrir a tela. Ler o Organizer entra na checagem
  antes de cada envio, junto com as capturas (§31).

**E a nossa captura global nunca veria este crash.** O `AP-FATAL` nasce do
`FlutterError.onError` e do `PlatformDispatcher.onError`: é o lado Dart. Um
`unrecognized selector` em Objective-C mata o processo antes, e o
`soupm_erro` fica sem uma linha. Então **"0 fechamentos" no painel quer dizer
"nenhum crash do lado Dart"**, não "nenhum crash" — e lido como "nenhum
crash" vira o §27 e o §37 dentro da própria tela que existe para avisar. São
dois casos em dois dias: um erro que o app vê e não reporta (o `code: 0` do
contracheque, sem `error_log`) e um que ele nem vê. A fonte de crash nativo é
o Organizer do Xcode, e ela é externa ao nosso log.

**Uma negativa era mais frágil que as outras, e eu não separei.** Das quatro,
a do simulador parecia a mais forte por ser empírica — mas é a única que
depende de o ambiente de teste rodar o plugin como o aparelho roda, e ele não
roda. Lição de método: ao somar evidências negativas, separar as que falham
por ausência (não achei) das que falham por impossibilidade (não poderia
achar). A do simulador era da segunda espécie e eu a contei como da primeira.

**A forma que engana é sempre a mesma: parecer uma resposta.** O silêncio do
simulador parecia resultado ("rodei e não deu crash"). No mesmo dia, a sessão
do painel quase usou uma prévia de público como se fosse a lista inteira —
20 nomes de verdade, formatados igual, sem nada na tela dizendo que eram 20
de 129. O que a salvou foi um resto que não fechava: 184 onde o cadastro
dizia 186. Ausência que parece resposta e amostra que parece total são o
mesmo defeito de leitura, e os dois só se desfazem perguntando **de onde o
número veio**, não olhando para ele.

**Detalhe de operação.** O App Store Connect **não mostra a pilha** no
navegador: só "Abrir em Xcode". O Xcode abre o Organizer com o relatório, e é
lá que está o `Exception Reason` e a `Last Exception Backtrace`. Sem isso, o
que se vê é só data, aparelho e o comentário do tester.

**Detalhe do CocoaPods.** Depois de subir o plugin, o `pod install` falhava
repetindo `CDN: trunk URL couldn't be downloaded ... Error in the HTTP2
framing layer`. Os mesmos arquivos baixavam normalmente com `curl` — é a rede
interna do CocoaPods, não a conexão. A saída foi um laço que lê a URL da
mensagem de erro, baixa com `curl --http1.1` para o lugar certo em
`~/.cocoapods/repos/trunk/Specs/...` e repete. Foram três arquivos.

---

## 52. Quatro maneiras de olhar para um número e não ver nada

**O dia (29/10/2026).** A escada de níveis foi reduzida a três degraus, a
regra antiga saiu, e no caminho apareceram quatro defeitos de **leitura** —
não de código. Cada um tinha a mesma forma: alguma coisa parecia uma resposta
e não era. Dois foram da sessão do painel, dois desta; os quatro valem para
quem vier depois, porque nenhum seria pego em revisão de código.

### 1. Regra nova não é regra certa

A sessão do painel previu, com segurança, que o vigia recém-escrito não
apontaria nada, *"porque as regras foram feitas ontem"*. O vigia apontou **17
unidades sem ninguém no degrau de Comando**, entre elas o gabinete do
Subcomandante-Geral e a Corregedoria.

A suposição era que **recência implica correção**. O vigia não mede a idade da
regra, mede se ela **cobre o mundo** — e aquela nasceu, no dia anterior, já
sem 17 unidades.

E a metade que completa: se o vigia tivesse sido construído "para o futuro",
como ele mesmo foi descrito ao usuário ("o valor dele aparece em três meses"),
seria uma tela que ninguém abriria hoje — e o Subcomandante-Geral seguiria
com o alcance errado até alguém reclamar.

### 2. Medir a fonte não é medir o efeito

A conclusão seguinte foi que três coronéis **tinham perdido acesso**. Era
falso. O campo `soupm_nivel.escopo` existia, dizia `unidade`, e foi lido como
se filtrasse dados. Ninguém procurou **quem lê esse campo**: nenhum PHP da
API, nenhum endpoint do Mapa da Força. Era rótulo.

> Sem achar o consumidor, *"o campo diz X"* não autoriza dizer *"acontece X"*.

Dois minutos de `grep` na API e no app desfizeram a conclusão. E o campo era
pior que inócuo: o app **imprimia o valor cru na tela** do Perfil — lia-se
`Escopo: pmrr` —, o que só apareceu quando alguém abriu o aplicativo e olhou.

A mesma armadilha pegou esta sessão em escala menor, no mesmo dia:
`has_table_privilege(oid, 'SELECT')` devolveu **TRUE** para uma tabela e a
leitura falhou com `permission denied for schema`. Privilégio de tabela sem
`USAGE` do esquema é um "sim" que não serve. A função respondeu com exatidão à
pergunta que foi feita, e não à que importava.

### 3. Foi o teste que mostrou; a leitura não mostrava

O script que remove a regra antiga foi lido, revisado e parecia correto.
Rodado num Postgres local **sem regras cadastradas**, pôs **todo mundo como
Militar comum**: a área Gestão sumiria para todos os 3 mil militares, em
silêncio.

Nenhuma leitura do SQL mostra isso, porque o defeito não está no texto — está
na **interação entre o texto e um estado do banco**. O script ganhou uma trava
que recusa esse estado (§50: o interruptor diz o estrago, não só a
precondição), e ela existe porque o teste rodou, não porque alguém foi
cuidadoso lendo.

### 4. Medida que não convive com outra medida não se corrige

O melhor achado do dia não foi um número, foi uma **vizinhança**. E o
mecanismo importa tanto quanto o princípio, porque é ele que dá para repetir:
as duas medidas têm de estar **na mesma tela, lado a lado, medindo a mesma
coisa por caminhos diferentes**. Não basta as duas existirem; elas se
corrigem porque quem lê uma lê a outra no mesmo rolar de página.

- A sessão do painel pôs duas contagens na mesma tela e, em dez minutos, uma
  denunciou a outra: 97 "coronéis" contra 78. Ela contava **linhas** da
  `vw_users_unidade_comando_groups`, que tem uma linha por grupo, e não
  pessoas. Se as duas tivessem errado do mesmo jeito, ninguém veria nunca.
- Horas depois, a quinta pergunta do vigia explicou um achado **da segunda
  pergunta do mesmo vigia**: a Cel GISELLY aparecia como "coronel que não vê o
  Mapa da Força" sem motivo conhecido. O motivo era estar em dois grupos.

E o defeito que isso destravou é o que fecha o §52, porque é o pior tipo:

```sql
SELECT nivel::int, id_posto::int FROM public.vw_users_unidade_comando_groups
 WHERE ltrim(matricula::text, chr(48)) = ltrim($1, chr(48)) LIMIT 1
```

`nivel` é `sec_users_groups.group_id`, e a visão tem **uma linha por grupo**.
`LIMIT 1` **sem `ORDER BY`** faz o nível sair da linha que o planejador
devolver primeiro. Para 13 militares — entre eles um coronel e um cabo do DTI
cujo grupo é o de Administrador — o acesso **mudava sozinho entre execuções**.

**Um erro instável é pior que um erro constante**, e não por ser maior: é
porque ninguém consegue reproduzi-lo para acreditar nele. O militar que
perdeu a Gestão hoje e a recuperou amanhã nunca teria como provar que
aconteceu.

A correção não foi um desempate melhor; foi parar de sortear. A regra passou a
perguntar *"pertence ao grupo N?"* (`= ANY(niveis)`) em vez de *"o grupo
sorteado é N?"*. O desempate entre níveis — o maior vence — sempre esteve
certo; o que faltava era **todos os candidatos chegarem até ele**.

E aqui está a parte que mais engana numa investigação: **o defeito estava um
passo antes do lugar onde ele aparecia**. O sintoma era o degrau errado, e o
código que escolhe o degrau (`ORDER BY ordem DESC LIMIT 1`) estava correto o
tempo todo. Quem fosse olhar só ali — que é onde o sintoma mora — concluiria
que estava tudo bem, e teria razão sobre aquele trecho.

### O que fazer com isto

- Antes de afirmar um efeito a partir de um campo, **ache quem lê o campo**.
- Contagem e lista nominal na **mesma tela**, sempre que couber: medida
  sozinha não tem como se desmentir.
- Script de banco se **roda** num Postgres local antes de produção, inclusive
  nos estados em que você acha que ele não será rodado.
- `LIMIT 1` sem `ORDER BY` numa consulta que decide permissão é um sorteio.
  Numa visão com mais de uma linha por chave, é um sorteio silencioso.

---

## 53. Quando o instrumento mente, a investigação anda para o lado errado

**O dia (29 e 30/10/2026).** O §52 é sobre olhar um número e não ver nada.
Este é o irmão dele: olhar pelo lugar certo e o **instrumento** devolver
silêncio, que se lê como resposta. Seis vezes em dois dias, em seis camadas
diferentes, sempre com a mesma forma — nada deu erro.

| Camada | O que o instrumento fez | O que eu li |
|---|---|---|
| `debugPrint` | corta a linha perto de 1024 caracteres | "o servidor não devolveu os campos novos" → fui atrás de opcache, que não tinha nada a ver |
| PHP → JSON | array vazio vira `[]`, que é **lista**, não objeto | `as Map?` explodiu, a carga morreu, e a tela seguiu mostrando o valor velho **sem nenhum erro visível** |
| `str.replace` sem conferência | a substituição não casou e não avisou | o PHP subiu sem a função; `Call to undefined function` foi engolido por um `try/catch` de seção |
| phpPgAdmin, "Paginar resultados" | embrulha o script num `SELECT COUNT(*) FROM (...)` | `syntax error at or near "INTO"`, num SQL correto |
| phpPgAdmin, resultado | mostra só a **última** instrução, e o script terminava em `COMMIT` | "Nenhuma linha encontrada" depois de um `UPDATE` que tinha funcionado |
| sonda | aceita qualquer HTTP abaixo de 500 | `fcm` com **404** e `legislacoes` com **401** marcados "Normal", 99–100% de disponibilidade |

**O que quebrou o ciclo, nas duas vezes em que quebrou.** Não foi olhar mais
fundo na mesma pista: foi **testar se a pista era confiável**. No caso do
opcache, pus um header de marca (`X-Mapa-Efetivo: v2`) e ele apareceu — ou
seja, o código novo estava rodando e o mentiroso era o log. No caso do
`COMMIT`, li a tabela em vez de aceitar "SQL executado".

**Regra:** quando a evidência for uma **ausência** (não apareceu, não
retornou, não registrou), a primeira pergunta não é "por que o sistema não
fez?" e sim "**o meu instrumento mostraria se tivesse feito?**". Uma marca
conhecida responde isso em um passo.

**Corolário para `replace` e `sed` em scripts de edição.** Toda substituição
leva `assert` (ou conferência do resultado). Eu pus `assert` em duas de três e
**a que ficou sem foi exatamente a que falhou** — não por azar: a que eu achei
óbvia demais para conferir.

---

### A parte cara do dia: a fonte da previsão

Fiz o Mapa da Força mostrar previsto × existente somando
`vw_grade_mapa_forca_previsao_efetivo`: **1.579 vagas**. Contra os 2.459
militares, a tela anunciou **"155% ocupado, excedente de 880"**.

Era o contrário. Medido depois:

| Fonte | O que é | Cobertura |
|---|---|---|
| `vw_grade_..._previsao_efetivo` | distribuição por unidade | **6 de 12 comandos, 15 de 46 unidades, 58 de 304 subunidades** |
| `posto_quadro_previsao` | o quadro autorizado (Lei 904/2013 + Lei 969/2014) | **3.002**, PMRR inteira |

Com a fonte certa: **82% ocupado, faltam 543**. A tela dizia sobra onde há
falta, numa tela de comando. E não havia bug nenhum: o numerador contava a
corporação toda e o denominador um terço dela.

**O erro não foi somar errado, foi somar sem perguntar o que a fonte cobria.**
Antes de usar uma tabela como denominador, medir a cobertura dela contra o
numerador — e, se não cobrir, o número não serve, por mais que a consulta
esteja correta.

**Três detalhes que vieram junto:**

- **Número redondo escrito à mão.** O banner dizia "Previsto 3.500 militares"
  desde 12/06/2026, string literal num commit de interface, nunca calculada de
  nada. É o §23 outra vez (os 15 dias por ano). O usuário é que perguntou "a
  previsão não era 3.500?" — e a pergunta dele é que expôs o problema inteiro.
- **Join sem chave declarada.** `posto_quadro_previsao.fk_post_quad_cod` só
  *parece* apontar para `posto_quadro.poqu_cod`: `pg_constraint` devolve lista
  vazia. O endpoint passou a **medir** (todas as 61 linhas têm de achar par) e
  a recusar a consulta se não fecharem. Deu `true`, mas podia não dar — e um
  join errado por nome não dá erro, devolve número plausível.
- **A decisão final foi tirar a tela.** Construí a saída honesta (suprimir o
  percentual onde a previsão é menor que o efetivo, escrever a cobertura).
  Funcionava. O usuário cortou mais fundo: *"não faz sentido com dados
  incompletos"*. **Uma tela que precisa de um parágrafo explicando por que os
  números não fecham é uma tela que não devia mostrar aqueles números.**

**E o que fecha o §53 com o §52:** número inventado é ruim porque é falso;
número do banco com metade do cadastro vazio é ruim porque **parece medido**.
O segundo engana mais, e engana justamente quem confere.

---

## 54. O custo eu media; a população que ele compra, não

**O dia (03/11/2026).** Depois de aplicar o r17 do Operar e fazer o aviso
pessoal carregar o texto real, o usuário fez a pergunta certa: *"esses vigias
são a forma profissional de ter essas notificações? o Operar já não manda
notificações web? não seria só incorporar junto à do Sou PM?"*

Ele estava certo na direção, e eu estava errado na conta — e o erro tem uma
forma nova, que não está no §52 nem no §53.

### O argumento que parecia decisivo

O "escalado" (militar lançado numa escala) era o único cenário sem aviso
nenhum. Resolvemos por fora, com um vigia (cron) que lê a tabela `lancamento`
e chama a nossa API. Ao ser questionado, eu defendi levar isso para **dentro**
do Operar, e o argumento era funcional, não estético:

> o vigia só alcança quem tem o Sou PM; chamar de dentro passa pelo portão
> único do `push_web`, que entrega ao Sou PM **e**, para quem não tem o app,
> cai no Web Push do navegador.

Verdade em cada palavra. Eu já ia pagar o preço: o `escala.py` é um dos 18
arquivos da **seção 2** do `MANIFESTO-SHA256.txt`, e divergência ali **para a
instalação** do pacote seguinte — num sistema que recebeu r13, r14, r15 e r17
em poucos dias.

### A medição que derrubou o meu próprio argumento

| | Militares |
|---|---|
| com o Sou PM e push ativo | **1.505** |
| com assinatura de Web Push no Operar | **18** |
| dos 18, quantos também têm o Sou PM | **0** |

E a amostra real, o envio da Expoferr de 02/11: **331 aceitos, 140 recusados
por `sem_aparelho`**. Eu havia tratado esses 140 como a população do Web Push.
**Não são.** Eles não têm o Sou PM *nem* assinatura no navegador: hoje não
recebem por caminho nenhum, e **nenhuma mudança de código os alcança**.

O que o caminho de dentro compra são **18 pessoas** — 3,8% dos 471 escalados.
O `escala.py` não foi tocado. A chamada de três linhas ficou guardada como
proposta, para pedir ao GAPE que incorpore: incorporada, não há divergência
nunca mais, e **essa** é a forma profissional.

### A regra, que é diferente das do §52 e do §53

O §52 é sobre ler um número e não ver nada. O §53 é sobre o instrumento
devolver silêncio. Este é um terceiro: **a afirmação medida de um lado e
estimada do outro.**

Eu medi o custo com precisão (o manifesto, a seção, o que para a instalação) e
**estimei** o benefício de cabeça, a partir de uma inferência que parecia
óbvia — "quem não tem o app usa o navegador". A decisão é uma divisão, e eu
tinha numerador medido e denominador palpitado.

> Antes de pagar um custo de manutenção por um argumento de arquitetura,
> **contar a população que o argumento alcança.** "Esse caminho atende mais
> gente" é uma afirmação sobre quantas pessoas, e quantas pessoas se conta no
> banco, não se deduz do desenho.

### Três coisas que a mesma medição corrigiu de passagem

**Eu disse "é um sítio só"; são três.** Medi o `escala.py` e generalizei. Os
`INSERT INTO lancamento` são três (`escala.py:2082`, `autoriza.py:1031`,
`setor.py:236`), e medir cada um **mudou a decisão dos três**:

| Sítio | O que a medição disse |
|---|---|
| `escala.py` | o escalar normal, sem aviso — mas é seção 2 (acima) |
| `autoriza.py` | **já coberto**: o `_avisa_mudanca` avisa quem sai *e quem entra*, com o texto real desde hoje. Pôr "escalado" ali avisaria **duas vezes** |
| `setor.py` | **não avisa ninguém** (zero referências a `push_web`); e está **fora do manifesto**, então consertar é de graça |

É o §50 outra vez — "não achei no arquivo que abri" lido como "não existe" —
mas com um proveito que vale guardar: **medir sítio por sítio achou um já
resolvido e um de graça.** A generalização teria produzido um aviso duplicado
e deixado o gratuito de fora.

**A rota não abria nada, e nada denunciava.** O vigia nasceu mandando
`?abrir=escala`. O mapa autoritativo é o `app_campo/push.js:19` do Operar:

```js
var TELAS = { avisos: 1, conversa: 1, comunicados: 1, encaminhar: 1, mais: 1, inicio: 1, mapa: 1 };
```

e o `abreTela(t)` faz `if (!TELAS.hasOwnProperty(t)) { return; }`. `escala` não
está na lista: a notificação chegava, o militar tocava e **nada abria** — sem
erro, sem log, sem teste que pegasse. O documento do GAPE dizia `inicio`; eu
escrevi `escala` porque soava melhor. **Lista branca que recusa em silêncio é
um `[]` do §53 com outra roupa**, e a regra que fica é a do §50: nome
plausível não é nome válido, e nome válido se lê na lista, não se deduz.

**Log vazio não prova que o vigia rodou.** O log dele é silencioso de
propósito (cron de um minuto; 1.440 linhas/dia dizendo "nada" não servem a
ninguém) e o arquivo de estado só muda quando há envio. Então o vazio provava
igualmente *"rodou 47 vezes e calou"* e *"nunca rodou"* — o §53 dentro da
própria vigilância. Conserto: **toda execução toca um arquivo de batimento**
(`/var/lib/dti-soupm/aviso_escala.vivo`), e o `mtime` responde num `ls`, sem
inflar log. Provado logo depois: batimento às 11:50:01 e 11:51:01, sem
ninguém rodar nada.

**Regra:** vigia que não tem como provar que está vivo é um indicador que só
mente para cima. Marca positiva (um arquivo tocado, um header de marca) custa
uma linha e responde em um passo.

### O fecho, no dia seguinte à mesma lição: o guarda casou com o meu comentário

Ao pôr o conferidor das mudanças no cron, o script tinha um guarda de
idempotência: `grep -q 'conferir_mudancas'` no crontab, para não instalar duas
vezes. Ele respondeu "já estava no cron, nada a fazer" — e **não havia
instalado nada**. O que ele casou foi o **comentário que eu mesmo escrevera
minutos antes**, ao desligar o vigia:

```
# o /opt/dti-soupm/conferir_mudancas.sh acusa, e basta descomentar esta linha.
```

Perguntar *"já está instalado?"* com `grep` por nome mede **menção**, não
instalação — e a menção mais provável num arquivo de configuração é a do
comentário que explica a coisa. O certo é procurar **linha ativa**:
`grep -cE '^[^#]*conferir_mudancas'`. O mesmo vale para `systemctl cat | grep`,
`crontab -l | grep` e qualquer `.conf`: **comentário é texto, e `grep` não sabe
a diferença.**

E a parte que fecha com o resto do §54: foi a **conferência depois** que pegou,
não o cuidado antes. O script disse "nada a fazer" com exatidão — e eu só
descobri que ele não tinha feito nada porque li a listagem que vinha logo
abaixo e não achei a linha lá. Toda instalação idempotente tem de **imprimir o
estado medido depois** (quantas linhas ativas existem agora), não só anunciar o
que decidiu fazer.

### O fecho do §54: a lista branca que não recusa, rebaixa (04/11/2026)

Ao medir o tráfego de notificações para montar a tela do painel, `desescalado`
aparecia com **0 pedidos** em todo o histórico, contra **160 `RETIROU`** no
registro do Operar desde o deploy. Prova convincente de defeito — e eu estava a
um passo de relatar assim.

Era rótulo. O `soupm_push.py` do Operar tinha a própria lista de tipos, com
cinco itens, e `tipo if tipo in TIPOS else "aviso"`: tudo fora dela era
**entregue como `aviso`**, sem erro nem log. Os 71 envios de `aviso` das
últimas 24 h tinham todos o título "Você saiu da escala". O cenário funcionava
e entregava; só aparecia no banco como se nunca tivesse rodado.

O segundo estrago é o que dói: **`aviso` não está em `tipos_urgentes`**, então
nada disso furava a janela de silêncio 22h–06h — inclusive o pedido de apoio,
que é o que não pode esperar o amanhecer. A medição que justificou cadastrar
`apoio` como urgente estava sendo anulada por aquela linha.

**A regra.** O §54 já dizia que lista branca que **recusa** em silêncio é um
`[]` do §53 com outra roupa. Esta é pior: a que **rebaixa** entrega algo
parecido com o certo, então não há buraco para alguém notar — o defeito só
aparece quando se conta por tipo. Toda tradução de valor entre dois sistemas
(tipo, estado, código de erro) precisa **falhar alto ou registrar o que
trocou**. A correção manteve o rebaixamento, porque entregar vale mais que
rotular, e acrescentou o `log.warning` que faltava.

**E uma lição de leitura:** "0 no banco" e "160 no sistema de origem" não
provam que o caminho está quebrado. Provam que o caminho **não está gravando o
que eu esperava** — que é uma afirmação sobre o meu instrumento, não sobre o
mundo (§53). O que desfez o engano foi perguntar o que os 71 `aviso`
**diziam**, em vez de contar quantos eram.

### O custo previsto se realizou, e o que o pagou (04/11/2026)

O pacote r18 do Operar chegou no mesmo dia em que eu documentava que mexer em
arquivo de seção 2 **para a instalação do pacote seguinte**. A pré-validação
mediu: **28 OK e 4 DIFERENTE**, os quatro nossos. Três coisas resolveram, e são
as que ficam:

**Achar o original pelo HASH, não pelo backup mais recente.** O manifesto diz
qual hash cada arquivo tem de ter; procurar por aquele hash desmontou o
palpite — o `push_web.py` original estava no pacote do **r15** e o `voto.py` no
do **r14**, porque o r17 não trocou esses dois. "Restaurar do backup mais
recente" teria posto base errada.

**Merge de três vias, não re-rodar o patch por âncora.** O impulso era
re-executar os scripts que ancoram em texto — e o pacote mexe justamente nesses
arquivos, então âncora é o lado frágil. `git merge-file` pega o **diff real**
entre o original e a nossa versão e o aplica sobre o novo: 0 conflitos nos
quatro.

**0 conflitos não prova que nada se perdeu.** A conferência que fecha compara as
duas direções: as linhas que o nosso acrescentou ao original têm de ser as
mesmas que o merge acrescentou ao pacote novo (+18/−1, +44/−1, +360/−6, +25/−0,
iguais dos dois lados). Sem isso, "merge limpo" é uma afirmação sobre a
ferramenta, não sobre o conteúdo.

**E o "COMMIT à mão" num passo de dados, sem sessão interativa:** rodar o
`UPDATE` em `START TRANSACTION`, ler o `ROW_COUNT()`, dar `ROLLBACK` e conferir
que voltou a zero; só então repetir com `COMMIT`. É o §6 aplicado a produção — e
foi o ensaio que me deu confiança de seguir quando um número não bateu.

**O número que não bateu.** O roteiro esperava 6 escalas e 24 postos; havia 5 e
20. Em vez de aceitar ou abortar, medi a causa: a frente não existe em 08/11 (as
frentes operacionais vão de 03 a 07/11), e 5 × 4 = 20 fecha com a regra do
próprio roteiro. Seguir foi certo **porque a causa foi medida**, não porque o
número era parecido.

### A conferência cobriu o que eu tinha em mente, não o que o comando alcançou (04/11/2026)

Escrevi um script para automatizar a remontagem do nosso código depois de um
pacote do GAPE, e fui testá-lo com uma ideia que parecia à prova de falha: os
serviços já rodam da memória, então um ciclo `--antes` + `--depois` mexe só em
arquivos em disco e **tem de terminar byte a byte onde começou**. Guardei o
sha256 **dos quatro arquivos que têm código nosso**, rodei o ciclo, comparei:
idênticos. Serviços de pé, 27 marcas presentes. Declarei provado.

Estava errado, e o erro não estava no script — estava na conferência. O
`--antes` age sobre os **32** arquivos do manifesto, não sobre os nossos
quatro. Com o pacote já instalado, todos os 32 divergiam da base esperada, e
ele "restaurou" os 32 para a versão anterior. O `--depois` consertou só os 20
que são `.py` de `servidor/app/` (um defeito do script: ele usava o **nome** do
arquivo, não o caminho — e `index.html` existe em quatro pastas). Resultado: os
**12 arquivos de front-end ficaram no r17** — inclusive o `sw.js` do app, que
voltou a anunciar a versão antiga, e o `painel.js` e os `relatorios.js` da
mudança que o pacote trazia.

O que me salvou não foi a conferência: foi a guarda que escrevi **depois**, ao
corrigir o script, que imprime "16 de 32 arquivos já são os do pacote". Aquele
**16** era o número errado — devia ser 28 — e foi ele que me fez olhar o
conjunto inteiro.

**A regra.** Quando um comando alcança um conjunto, a conferência tem de cobrir
**o conjunto**, não a parte que eu estava pensando. "Os quatro voltaram
idênticos" é uma afirmação verdadeira e irrelevante quando o comando mexeu em
trinta e dois. É parente do §52 (medida que não convive com outra não se
corrige) e do §53 (o instrumento responde outra pergunta), com uma diferença
que vale guardar: aqui o instrumento estava **certo**, e o recorte estava
errado. Antes de rodar algo que mexe em muita coisa, a pergunta é "**o que este
comando toca?**" — e é essa lista, não a minha lista mental, que vai para o
antes-e-depois.

**E uma segunda, sobre testar em produção:** a ideia de que "os serviços rodam
da memória, então o disco é seguro" vale para o Python já importado e **não**
vale para o que é servido do disco a cada pedido — JavaScript, HTML, service
worker, arquivo de plano. Um teste "sem reiniciar" é inofensivo só para a parte
que o processo já leu.

### O botão "Atualizar" levava a um 404 no iPhone (04/11/2026)

Achado ao preparar um link para mandar por WhatsApp a quem não tem o app. O
`tela_atualizacao.dart` abria `https://apps.apple.com/**us**/app/soupmrr/id...`
— e esse endereço responde **404**, no navegador e com User-Agent de iPhone. O
endereço **sem país** também. Só o `/br/` abre, e a página é a nossa.

A causa é o app ser **não listado** na App Store: ele existe só na loja
brasileira e não aparece em busca. Num app listado, a Apple redirecionaria a
loja errada para a certa e ninguém veria o problema; num app não listado, não
há para onde redirecionar.

O efeito é pior do que parece: a tela de atualização **obrigatória** só tem um
botão, e no iPhone ele não levava a lugar nenhum. O militar ficava preso numa
tela que manda atualizar e não deixa atualizar.

**A regra.** Link de loja se **mede**, não se escreve de cabeça: um `curl` com
`-o /dev/null -w '%{http_code}'` responde em um segundo. E, para app não
listado, o país no endereço é parte do endereço, não enfeite — a pergunta
"funciona?" tem de ser feita na loja de quem vai clicar. Vale para o link do
app, para o da tela de atualização e para qualquer link que vá num texto
mandado para a tropa.

### O mesmo código em dois ambientes: o aviso sai, para 18 em vez de 1.505 (06/11/2026)

Dois defeitos no mesmo arquivo, e os dois só apareceram porque alguém foi
olhar — nenhum deles acusa nada.

**O primeiro: o batimento provava que rodava, não que dava certo.** O
`lembrete_apresentacao.py` (avisa o militar 30 min antes do serviço) passou
dois dias quebrado, com **84 falhas** no log, por uma refatoração **minha**:
levei o `_lanc_corpo()` do `push_web.py` para o `dti_avisos.py` e não procurei
quem mais o chamava. O batimento que eu mesmo criei no §54 estava sendo tocado
a cada 5 minutos, exatamente como projetado — e marca positiva prova
**execução**, nunca **sucesso**. O conferidor de mudanças também não pegava: ele
responde "a marca está no arquivo?", e o que quebrou não foi um pacote do GAPE
sobrescrevendo nada, foi código nosso mudando de lugar. A vigilância certa para
script nosso não é procurar texto, é **rodá-lo em simulação e acusar exceção** —
foi o que o conferidor passou a fazer, e na estreia ele já achou um segundo
problema (o outro script não aceitava `--simular`).

**O segundo, achado ao conferir o primeiro, e maior:** `ELEICOES_PUSH_SOUPM=1`
e o caminho da chave **não estão** em `app.env` nem em `mysql.env` — estão em
linhas `Environment=` do unit `operar-producao`. O **serviço** as vê; um **cron**
que carrega os dois `.env` **não**. Medido nos dois ambientes:
`soupm_push.ligado()` devolve `True` no serviço e `False` no cron.

O efeito não é uma falha, é uma **entrega degradada**: sem a variável, o aviso
sai pelo Web Push, que tem **18 assinaturas**, em vez do Sou PM, que alcança
**1.505 aparelhos**. Ninguém vê erro. O log do push diz "enviado". Os 108
militares com apresentação às 20h de hoje receberiam — 18 deles.

E a razão de isso nunca ter aparecido é a parte que ensina: o aviso de
fechamento de 05/11 **funcionou** porque quem o disparou foi o escalante, pelo
`escala.py`, **dentro do serviço**. Eu li aquele sucesso como prova de que o
caminho estava provado, quando o que estava provado era o caminho do serviço. O
disparo por cron nunca havia rodado para valer.

**A correção** é um `/opt/dti-soupm/ambiente_push.sh` que os crons carregam e
que **lê as variáveis do próprio unit** (`systemctl show -p Environment`), sem
copiar valor nenhum: se o GAPE mudar o unit, o cron acompanha. E o conferidor
ganhou a pergunta que ninguém fazia — *"um cron alcança o Sou PM?"* — porque,
sem ela, o defeito volta calado no próximo pacote.

**As duas regras.**
- **Marca positiva prova execução; só o resultado prova sucesso.** O §54 criou o
  batimento para resolver "não sei se rodou", e ele resolve só isso. Vigia que
  confere presença precisa de um irmão que confere funcionamento.
- **Antes de confiar num caminho de entrega, medir no ambiente em que ele vai
  rodar.** Serviço, cron, linha de comando e container são ambientes diferentes,
  e um sucesso num deles não é prova para os outros — sobretudo quando a
  diferença é uma variável que faz o código escolher um canal pior **em vez de
  falhar**. Entrega degradada em silêncio é a forma mais cara do §54.

## 55. "A API existe" não é "a API funciona": a digital dentro do WebView

**O relato (06/11/2026).** O comandante toca em "Autorizar" dentro do SouPMRR
e lê *"Desbloqueio cancelado. Nada foi autorizado."* sem ter cancelado nada. O
mesmo em "Entrar no computador". O contorno que a tropa achou sozinha diz tudo:
**estavam autorizando pelo navegador.**

**A causa.** O SouPMRR abre o Operações num `InAppWebView` (WKWebView). O
WebKit **expõe** a API da digital (WebAuthn) dentro do WebView e **recusa** a
chamada. O guarda do Operar era:

```js
function waSuportado() { return !!(window.PublicKeyCredential && navigator.credentials && ...); }
```

Ele pergunta se a API **existe**, não se ela **funciona** — e a resposta é sim
nos dois casos. Então o código tentava, levava `NotAllowedError`, e esse é
exatamente o mesmo erro de quem recusa o Face ID de propósito. O código
escolhia a leitura errada e fechava a porta: sem digital e sem alternativa.

**A medição que fechou o caso**, no mesmo simulador, na mesma página, no mesmo
minuto — e é o formato que vale repetir, porque isola **uma** variável:

| Onde | Resposta | Erro |
|---|---|---|
| WebView (dentro do SouPMRR) | recusado em **9 ms**, sem nada aparecer | `NotAllowedError` |
| Safari | **11.034 ms**: o iOS abriu a folha "Iniciar Sessão" e esperou | `NotAllowedError` |

Mais de mil vezes de diferença no **mesmo** erro. E o campo
`isUserVerifyingPlatformAuthenticatorAvailable()` devolveu `NÃO` nos **dois** —
ele não serve para distinguir, porque o simulador não tem Face ID cadastrado.
Quem distingue é o **tempo**.

**A correção, sem versão nova do app na loja** (era sexta, a loja demora). O
critério de 1,5 s já existia quatro linhas acima, escrito pelo próprio GAPE
para outro fim. Recusa abaixo disso não é gente: o app.js passa a abrir a
confirmação na tela (método `app`, que o servidor aceita desde 01/10 — *"se
chegou no celular dele, desbloquear o celular já é a autenticidade"*) e o
entrar_pc.js passa a dizer a verdade e apontar o PIN. Cancelamento de verdade,
acima de 1,5 s, continua **não** autorizando.

**O que isto ensina, e vale muito além da digital.**

- **Detecção de recurso é uma pergunta sobre o ambiente, não sobre o objeto.**
  `typeof x !== 'undefined'` responde "existe aqui?", nunca "funciona aqui?".
  Num WebView, num iframe, num modo restrito, a plataforma deixa o objeto no
  lugar e nega a chamada. Quando o custo de errar é alto, teste o **caminho**,
  não o símbolo.
- **O mesmo código de erro pode ter duas causas opostas, e o tempo separa.**
  Aqui, 9 ms contra 11 s para o mesmíssimo `NotAllowedError`. Antes de tratar
  um erro como intenção do usuário, pergunte se o relógio concorda com um ser
  humano no meio.
- **O contorno que os usuários inventam é um dado.** "Estão autorizando pelo
  navegador" dizia, em cinco palavras, onde estava a variável — antes de
  qualquer log.
- **O §50 outra vez, pelo lado bom:** a saída já existia no código (o método
  `app`, pronto e aceito pelo servidor) e nunca era oferecida. A correção não
  inventou caminho novo; destravou o que estava escrito.

**O Android mediu diferente, e isso fecha a lição.** No mesmo teste, dentro do
WebView do Android, a resposta foi **"a API de digital nem existe"** (o user
agent traz `wv`). Lá o `waSuportado()` devolvia `false` e o militar **já caía
na confirmação** — no Android o defeito nunca existiu.

Os dois WebViews fazem a mesma coisa (não deixam a página usar a digital) e
**só um mente sobre isso**. O que transformou uma limitação conhecida num
defeito em produção não foi a limitação: foi a plataforma declarar um recurso
que não entrega. Por isso a regra acima não é "desconfie do WebView", e sim:
**quando o custo de errar é alto, teste o caminho, porque o símbolo pode
mentir — e nem todas as plataformas mentem igual.**

### O caminho que eu ia tornar obrigatório quebraria o acesso (06/11/2026)

Resolvido o §55, faltava o que o usuário realmente queria: a digital **dentro**
do app, não a confirmação pela sessão. Como o WebView não a oferece, a saída
parecia óbvia — o app manda para o navegador tudo que não é
`operar.pmrr.online`, e no navegador a digital funciona. Construí a ponte,
testei no iPhone e no Android, e os dois abriram o navegador certo.

Estava a um passo de torná-la o caminho **padrão e obrigatório** quando fui
medir o efeito colateral:

```
campo.py, _novo_aparelho(): "Liga o aparelho novo e desliga os antigos da
mesma matricula" — e e essa a rota que o operar_token.php chama.
```

E no banco: **1.827 militares, todos com exatamente 1 aparelho ativo**, nenhum
com dois, 2.815 revogados no histórico. No Operar, um militar é **um aparelho
só**.

Então a ponte não era um atalho: era um ciclo de destruição. Ir ao navegador
revoga o acesso de dentro do SouPMRR; voltar ao app revoga o do navegador.
Cada ida e volta custa um Primeiro acesso — e como caminho obrigatório teria
quebrado o acesso de todo comandante que usa os dois.

**O que eu tinha medido e o que não tinha.** Medi com cuidado que a ponte
*funciona*: abre o navegador certo, no domínio certo, nos dois sistemas. O que
não medi foi o que ela *custa* ao recurso que os dois lados dividem — o token
do aparelho. É o §54 outra vez, e por isso vale escrever a forma geral:

> Provar que um caminho **funciona** não é provar que ele **convive**. Antes de
> tornar um caminho o padrão, procure o recurso compartilhado entre o caminho
> novo e o antigo — sessão, token, trava, cota, arquivo de estado — e meça o
> que acontece com ele quando os dois existem ao mesmo tempo.

**O sinal que estava na minha frente.** O próprio Operar avisa, em texto, na
tela que eu vi duas vezes no teste: *"Trocou de celular? Faça o primeiro acesso
de novo neste aparelho: o antigo é desligado."* Eu li aquilo como instrução
para o militar, não como a regra do sistema que eu estava prestes a violar. Um
aviso escrito para o usuário final também descreve o modelo de dados.

**E o que salvou foi a pergunta do usuário, não a minha revisão.** Enquanto a
ponte era um botão opcional, o estrago ficaria restrito a quem tocasse nele por
curiosidade. Foi o pedido de torná-la obrigatória — "por padrão é usado a
digital, é obrigatório" — que me obrigou a olhar o custo de verdade. Pedido que
amplia o alcance de uma mudança é o momento certo para remedir as premissas
dela, não para apressar a entrega.

### A marca que o cliente escreve não prova nada (06/11/2026)

Para o "Entrar no computador" aceitar o PIN dentro do SouPMRR, o servidor
precisava saber que o aparelho veio do SouPMRR. A resposta parecia pronta: a
API do SouPM já mandava `'aparelho' => 'Sou PM'` ao criar o token, e **1.254 dos
1.827** aparelhos ativos estavam marcados assim. Era só ler o campo.

O que faltava perguntar: **quem escreve esse campo?** O cliente. E criar um
aparelho em nome de qualquer militar exige apenas matrícula (está na escala),
CPF (não é segredo entre colegas) e a senha da operação — que, nas palavras do
próprio código do GAPE, *"e uma so para todos"*.

Então aceitar o PIN por causa daquela marca abriria o caminho inteiro: forjar o
aparelho num POST, definir o próprio PIN, pedir o QR do login com a matrícula
alheia e entrar no Sistema como ela. Exatamente o que a regra da digital — que
eu ia afrouxar — existe para impedir.

**A regra.** Um campo só serve de prova se **quem o escreve** não for quem tem
interesse no resultado. Antes de usar qualquer marca para decidir permissão,
siga o caminho dela até a origem e pergunte quem pode escrevê-la. Marca escrita
pelo cliente é declaração, não prova; vira prova quando passa a depender de um
segredo que o cliente não tem — aqui, uma chave que mora nos dois servidores e
nunca chega ao aparelho.

**O que tornou o erro atraente** é a mesma forma do §53: a marca existia, estava
no banco, tinha volume (69% dos aparelhos) e batia com a realidade. Tudo isso é
verdade e nada disso a torna confiável. Dado abundante e correto ainda pode ser
dado que o adversário escolhe.

**E o detalhe que só apareceu ao medir a adoção:** a marca nasce quando o token
do aparelho é criado, e o nosso próprio `operar_api.dart` diz, em caixa alta,
que o app **não** pede token novo quando já tem um guardado — porque pedir
revogaria o aparelho de quem usa o Operar pelo navegador. Ou seja, a proteção
correta só alcança quem entrar de novo. Ao trocar o critério de uma permissão,
meça também **quando o novo critério passa a valer para quem já está dentro**:
uma regra certa que ninguém atende ainda é uma regra que não funciona hoje.

### `rsync -a` carrega o dono da SUA máquina, e derrubou a produção (11/11/2026)

Publiquei um arquivo de uma linha no Operar com `rsync -av`. Cinquenta segundos
depois a produção estava fora do ar, e o log do systemd dizia:

```
Failed at step CHDIR spawning /opt/.../python: Permission denied
```

O `-a` inclui `-o -g -p`: dono, grupo e permissão **da origem**. As pastas
`servidor/` e `servidor/app` passaram de `root:operar` para **`501:games`** — o
uid do meu Mac e o gid `staff`, que no Linux calhou de ser `games`. O serviço roda
como `operar`, perdeu o acesso ao próprio diretório de trabalho e nem começou.

**O que torna isso traiçoeiro:** o arquivo publicado estava perfeito — conteúdo
certo, SHA-256 batendo com o git, a conferência do script dizendo "todos os
arquivos batem byte a byte". O estrago não estava no conteúdo, estava no
**metadado** que ninguém confere. E a ideia de "preservar tudo" soa cuidadosa:
numa sincronia entre máquinas com usuários diferentes, preservar dono é
justamente o erro.

**A regra.** Publicar de uma máquina para outra vai com
`--no-perms --no-owner --no-group`, e o dono/modo do destino se põe **explicitamente**,
pelo padrão da árvore de lá (aqui, `root:operar`, 640 nos arquivos e 750 nas
pastas). `rsync -a` é para cópia dentro da mesma máquina.

**E a segunda lição, do mesmo minuto:** a conferência pós-reinicio do meu script
dormia 4 segundos fixos e imprimiu `activating` com `HTTP 000`. Eu quase li como
"ainda subindo" — era o serviço **falhando**. Espera com prazo fixo não distingue
"demorou" de "morreu": o certo é esperar a porta responder 200, com teto, e dizer
quantas tentativas levou.

### O teste que roda como root não testa o serviço (06/11/2026)

A chave que prova ao Operar que o pedido veio do SouPMRR nasceu `600 root:root`.
O serviço roda como **`operar`**. Ele nunca conseguiu ler, e **nada acusou**: o
acesso continuou funcionando, o aparelho nascia sem a marca, e só o "Entrar no
computador" seguia negando — que era exatamente o que eu estava consertando.

O que me deu confiança foi o meu próprio teste: rodei a função de leitura no
shell e ela respondeu `True`. Como root. O ambiente do teste não era o ambiente
do serviço, e a resposta certa à pergunta errada parece uma resposta certa.

Duas coisas tornam este caso exemplar:

- **A especificação estava ao lado.** No mesmo diretório havia outra chave do
  mesmo serviço, `640 root:operar`, funcionando há dias. Ao criar um arquivo que
  um serviço vai ler, o vizinho que ele já lê **é** a especificação — compare
  com ele antes de inventar a permissão.
- **Só se descobriu porque o fim do caminho foi medido.** Eu podia ter parado em
  "a chave existe nos dois lados, os hashes batem" — e estava tudo verdadeiro.
  O que desfez o engano foi ir ver o que o banco gravou na ponta: `Sou PM` em
  vez de `Sou PM (verificado)`.

**A regra:** teste com a identidade de quem vai executar
(`sudo -u <usuário do serviço>`), não com a sua. É o §53 na camada do sistema
operacional: o instrumento (o meu shell) tinha um privilégio que o sujeito do
teste não tem, e por isso respondia sim quando a resposta era não.

---

## 56. O painel sabia há duas semanas; ninguém perguntou (11/11/2026)

**O que estava acontecendo.** A barra de abas do iPhone deixava de desenhar. O
`_BarraIos` calculava a folga de baixo assim:

```dart
base > 0 ? (base - 12).clamp(8.0, base) : 16
```

`clamp(min, max)` exige `min <= max`. Com a área segura de baixo entre 0 e 8 —
o que o iOS produz em transição de teclado e de rotação — o mínimo (8) passava
o máximo (`base`), e o Dart lançava `Invalid argument(s): 8.0` **dentro do
build**. O militar via a barra de abas sumir.

A medição, que estava no banco o tempo todo:

| | |
|---|---|
| vezes | **490** |
| militares | **119** |
| aparelhos | **121** |
| plataforma | **só iOS** (a barra solta de vidro é do `_BarraIos`) |
| versões | 2.2.0, 2.2.1 e **2.3.0** — a que está nas lojas |
| desde | 27/10/2026, e a base só guarda erro a partir de 23/10 |

E o fecho que não deixa dúvida: em toda a janela de retenção, **todo**
`AP-FATAL-ArgumentError` da base é este defeito. Não é um entre vários; é o
único.

### As três coisas que isto ensina

**1. Ter log não é olhar o log.** Esta é a diferença entre o §51 e este. Lá, o
defeito morava num relatório da Apple que a gente não lia — fonte externa,
desculpa razoável. Aqui ele morava na **nossa** tabela, com o nosso código de
erro, numa consulta de quatro linhas, por duas semanas e meia. O log foi
construído na fase 0 da 2.2 justamente para isso, funcionou perfeitamente, e
não serviu de nada, porque ninguém fez a pergunta.

O plano já prevê o conserto, e ele não é "olhar mais": é o painel **empurrar**
(PAINEL_ADMIN §5.13, alertas — "código de erro 3× acima da média"; e o
relatório semanal do §5.16). Enquanto o número só existir para quem for buscar,
ele vai continuar existindo para ninguém.

**2. Esperar o militar avisar é esperar um canal que mede 5 em 13 dias.** Medido
no mesmo minuto: `soupm_feedback` tem **5 mensagens no total**, de 29/10 a
06/11, **nenhuma** citando barra, aba, menu, sumir, branco ou cinza. 119
militares atingidos, zero relatos. E o que isso prova não é que o app esteja
bom: prova que **o canal não é detector**. Um defeito mudo (a barra some, o
militar fecha e abre, volta ao normal) nunca chega ao feedback.

**3. O achado veio de outra pergunta.** Eu não estava procurando crash: o
usuário pediu o status do SouPM, e a contagem de erro estava na mesma tela que
a fila de push e a sonda. Painel que mostra coisas vizinhas faz achado por
colisão — é o §52 item 4 ("medida que não convive com outra não se corrige")
funcionando a favor, pela primeira vez neste arquivo.

### E a regra de código, que é pequena mas vale

**`clamp` cujos limites vêm de fora pode não ter resposta.** `base` é a área
segura: quem decide é o iOS, em pleno meio de uma animação. Todo `clamp(a, b)`
com `a` ou `b` calculados precisa que `a <= b` seja **garantido**, não provável.
Aqui o limite de cima era inútil de qualquer jeito (`base - 12` é sempre menor
que `base`): o que a linha queria dizer era só "no mínimo 8".

A conta saiu para uma função com nome (`folgaDeBaixo`) e cinco testes. Três
falham contra o código antigo, e o de `base = 4` reproduz, no `flutter test`, a
mensagem exata que estava em 490 linhas do banco — que é o que separa "corrigi"
de "acho que corrigi".

---

**O avesso, um mês depois (09/12/2026): a tela mais usada não registrava.**
Um militar sem lotação ativa no SIGRH via `LG-FUNC` ao entrar, e o
`soupm_erro` não tinha uma linha de `LG-FUNC` na história. A tela de login com
senha mostrava o cartão de erro e só fazia `debugPrint`; nenhum código LG- de
senha jamais chegou ao banco, e o evento `sessao.entrar` do catálogo nunca foi
enviado. A biometria registrava (303 `LG-BIO-*`), e foi o contraste entre as
duas que mostrou o buraco. **Regra:** "zero erros" de uma tela que tem cartão
de erro é suspeita, não boa notícia — conferir que o código chega ao banco
provocando o erro uma vez, antes de confiar na contagem.

---

## 57. O prazo não era nosso, e por isso ninguém olhou (18/11/2026)

**O que aconteceu.** O usuário pediu para incluir uma matrícula na lista que
recebe aviso de escala. Instalei o Firebase CLI para publicar, e o deploy
morreu numa linha:

```
Error: Runtime Node.js 20 was decommissioned on 2026-10-30.
To deploy you must first upgrade your runtime version.
```

Conferido na tabela oficial do Google (`docs.cloud.google.com/functions/docs/runtime-support`):

| Runtime | Depreciação | Descontinuação |
|---|---|---|
| nodejs20 | 2026-04-30 | **2026-10-30** |
| nodejs22 | 2027-04-30 | 2027-10-31 |
| nodejs24 | 2028-04-30 | 2028-10-31 |

As três Cloud Functions de push do app (`notificarEscala`, `notificarTodos`,
`notificarMilitar`) estão em `nodejs20`. **Nenhuma pode ser republicada desde
30/10** — e ninguém notou por 19 dias, porque elas continuam funcionando: o
SIGE chamou a `notificarEscala` seis vezes só no dia em que isto foi escrito.

**Por que passou em branco.** Não houve erro, não houve queda, não houve
linha em log nenhum nosso. Um prazo de descontinuação não acusa nada: ele
simplesmente **retira uma capacidade futura**, e o sistema de hoje não muda de
comportamento. Os dois avisos que existiram — a depreciação em 30/04 e a
descontinuação em 30/10 — eram do Google, no painel dele e no e-mail da conta
`dtipmrr.developer@gmail.com`, não no nosso.

É o §16 outra vez ("ler os avisos de depreciação, não só os erros"), com uma
diferença que vale guardar: lá o aviso saía **na nossa saída de build**, a cada
`flutter run`. Aqui não sai em lugar nenhum que a gente abra. Depender de ler
o aviso só funciona quando o aviso passa na nossa frente.

**O risco que fica.** A política do Google é que, depois da descontinuação,
não se cria nem se atualiza, e workloads existentes **podem ser
desabilitados** — sem data anunciada. Ou seja: hoje funciona, amanhã pode não
funcionar, e no dia em que parar **não dá para corrigir rápido**, porque
corrigir exige justamente o deploy que está bloqueado. O conserto tem de ser
feito antes de precisar dele.

**O que a mesma medição mostrou, e é a saída.** A nossa API já manda push pelo
FCM direto, e isso não é projeto: é produção.

| | |
|---|---|
| `soupm_config` `notificacoes` | `envio_fcm: true` |
| conta de serviço | `~/private/soupm_fcm.json`, desde 30/10/2026 |
| cron | instalado (linha ativa) |
| pedidos registrados | **2.409 aceitos**, 465 recusados (módulo `operar`) |
| `push_modulo.php` | endpoint para outro sistema pedir, com chave por módulo, filtro e registro de cada pedido |
| `soupm_push_modulo` | o **SIGE já está cadastrado**, com limites, só `ativo = false` |

Então o caminho não é ressuscitar o runtime: é ligar o SIGE no caminho que já
existe (PAINEL_ADMIN §4.1b). Decisão do usuário em 18/11/2026: **migrar para a
nossa API** depois da apresentação dele. Subir o runtime para `nodejs24` fica
como conserto de emergência, se o Google desligar antes.

**As regras.**

- **Serviço de terceiro tem calendário, e calendário não dispara alarme.** Todo
  runtime, SDK ou API hospedada que o projeto usa entra numa lista com a data
  de descontinuação, revisada de tempos em tempos. Hoje são as Cloud Functions
  (`nodejs`), o Firebase (Firestore e FCM), o `targetSdk` da Play (SETUP §2) e
  o iOS mínimo.
- **"Funciona" e "pode ser consertado" são duas perguntas.** Um sistema pode
  estar de pé e já ter perdido a capacidade de receber correção. A segunda não
  aparece em monitoramento nenhum — só tentando publicar. Vale tentar um deploy
  de nada, de vez em quando, só para provar que o caminho de correção ainda
  existe.
- **Descobrir por acidente é sorte, não método.** Este achado veio de um pedido
  de cadastrar uma matrícula. Se o pedido não tivesse vindo, a próxima
  descoberta seria no dia em que o push parasse.

**Detalhe de operação.** O `firebase functions:log` **não devolve o texto das
mensagens** da função (só os eventos de infraestrutura: "Starting new
instance", "STARTUP TCP probe"). Procurar conteúdo ali é perder tempo — e pior,
um `grep` por matrícula casa no **timestamp**, que também é número, e devolve
linhas vazias que parecem achados. O texto está no Cloud Logging, no console.

**Três nomes de coluna que eu adivinhei no mesmo dia**, cada um custando uma
ida ao banco: `vw_buscar_policial.posto_graduacao` (é `post_grad_sigla`),
`soupm_push_pedido.criado_em` (é `recebido_em`) e, antes, o nome na mesma view
(é `poli_mili_nome`). Medir as colunas primeiro —
`information_schema.columns` — é uma consulta e resolve as três.

**A quarta, na mesma view, um mês depois (17/12/2026), e o teste que não podia
pegá-la.** O `contracheque_meses.php` lê o CPF do militar pela matrícula
autenticada, e eu escrevi `WHERE matricula::text = :m`. A coluna é
`poli_mili_matricula`. **Todo** pedido respondia `CC-ERRO-SERVIDOR`, e o
contracheque sumia da tela inicial.

O que torna este caso digno de registro não é errar o nome de novo — é **por
que nada pegou**. Eu tinha feito as duas conferências que o §18 manda:

| Conferência | O que ela alcançava |
|---|---|
| comparador contra os dois endpoints atuais, 746 militares, 2.953 pares | as consultas da folha, chamadas **direto por CPF** |
| teste HTTP depois do deploy | parou em `SESSAO_INVALIDA`, **antes** da consulta |

Nenhuma das duas passava pela resolução do CPF pela matrícula, que é a única
linha que eu havia escrito sem medir. O comparador pulava esse passo por
construção, e o teste HTTP não podia chegar nele sem uma senha real. Os dois
passaram, e os dois eram verdes sobre outra coisa.

É o §60 ("teste que não pode falhar não é teste") no caminho do deploy: antes
de aceitar um verde, perguntar **que linha do código ele executou**. E a
correção se mede antes de subir — a consulta nova foi rodada no banco com a
matrícula real, com e sem zeros à esquerda, e com uma inexistente, o que custou
uma ida e provou o caminho inteiro.

---

## 58. O aviso do contracheque derrubou o HTTPS (26/11/2026)

**O sintoma.** "Ninguém consegue entrar no app." O pmrr.online não respondia
em HTTPS. As outras portas (80, cPanel, SSH) respondiam normalmente, e a
máquina estava folgada: carga 0,44 e quase 2 GB de memória livres.

**O que parecia e não era.** Porta só a 443 fechada tem cara de firewall
bloqueando o nosso IP. Não era: no servidor, a 443 estava aberta e com
**362 conexões na fila**, enquanto a fila da 80 estava vazia. O Apache
simplesmente não chamava ninguém da fila.

**A causa.** Às 13:30 o `notifica_contracheque.php` avisou 3.271 militares de
que o contracheque de novembro tinha saído. Em 10 minutos chegaram **2.397
pedidos** do app, contra uns 300 em 10 minutos no resto do dia. Às 13:31 o
Apache bateu no `MaxRequestWorkers 150`. O placar mostrou os 149 processos no
estado **R** (lendo o pedido), parados por até 294 s, porque o `Timeout` é
300 e o `mod_reqtimeout` não estava instalado. Todos os clientes que seguravam
processo eram o próprio app (`Dart/3.13`, `Dart/3.7`). Não era ataque, e o
servidor não se recuperou sozinho em 40 minutos.

**Por que não se recupera.** Com o Apache cheio, o app desiste do pedido e
tenta de novo. Cada tentativa vira mais uma conexão na fila. Quando o Apache
finalmente a atende, ela fica parada em leitura até o `Timeout`. Um pico de 4
pedidos por segundo, que é pouco, se torna permanente.

**O que resolveu na hora.** `systemctl restart httpd`, depois de `httpd -t`.
O pico já tinha passado, e o servidor voltou com 4 a 13 processos ocupados.

**O que fica para o responsável pelo servidor** (o usuário preferiu que ele
mude; o ajuste foi desfeito e as cópias de antes estão no servidor):
- instalar e ligar o `mod_reqtimeout`;
- baixar o `Timeout` para 120. Os proxies do Operar e do nomear têm
  `ProxyTimeout` próprio;
- subir o `MaxRequestWorkers`. No `/etc/cpanel/ea4/ea4.conf` a chave é
  **`maxclients`**, não `maxrequestworkers`: com o nome errado, o
  `rebuildhttpdconf` ignora o valor sem avisar;
- mudar pelo WHM (Apache Configuration › Global Configuration), nunca no
  `httpd.conf`, que o cPanel reescreve.

**Regras.**
- Push para a tropa inteira é um pico de carga marcado no relógio. Antes de
  ligar um aviso para todos, conferir se o servidor aguenta a resposta, não só
  o envio.
- Porta que não conecta: olhar a fila (`ss -ltn`, coluna Recv-Q) antes de
  culpar o firewall. Fila cheia é o serviço que não atende; fila vazia com
  conexão recusada é o firewall.
- Estado do Apache sem depender da 443: `curl -s
  "http://127.0.0.1/whm-server-status?auto"` no servidor. Linha cheia de `R` =
  conexões paradas em leitura; de `W` = respostas demorando (PHP ou banco).
- Quatro sinais que **não** foram a causa, para não se perder na próxima vez:
  a reconstrução do `httpd.conf` de manhã, sites novos de outra pessoa no
  mesmo servidor, a atualização do Imunify de madrugada e o banco (com 11
  processos, folgado).

---

## 59. A planilha era a referência; quem sabe a regra é outra pessoa (09/12/2026)

**O que aconteceu.** A calculadora de inatividade (app desde setembro, API
desde 03/12) media o faltante do pedágio de 17% **na data da simulação**. O
comentário no código justificava com a planilha do IPER, célula E10 ("Data
Base"). O responsável pelos cálculos do IPER abriu a página de conferência e
corrigiu em três mensagens: o faltante é o de **31/12/2021**, fixo; conta só o
efetivo serviço na PMRR/CBMRR; e só os afastamentos até essa data descontam.

O sinal estava na própria conta: medido no dia da simulação, o pedágio
**diminuía a cada dia que passava** — quem esperasse quase não pagaria. Uma
regra legal cujo resultado depende de quando se olha deveria ter levantado a
pergunta antes de qualquer conferência.

**Por que demorou.** A planilha foi lida como regra, e ela é uma ferramenta:
o campo "Data Base" aceita qualquer data, e o uso certo dele não estava
escrito em lugar nenhum. É o §50 em outra camada — a planilha dizia o que ela
calcula, não o que a lei manda.

**O que funcionou, e é o motivo de a migração existir.** A correção foi feita,
testada e publicada **no mesmo dia, só na API**, sem versão do app nas lojas.
E a página de conferência, que mostra cada passo com o fundamento, foi o que
permitiu ao especialista apontar o erro olhando um print.

**Regras.**
- Regra legal transcrita de uma planilha se confere com **quem aplica a
  regra**, não só com a planilha. Planilha diz a conta; não diz qual data pôr.
- Desconfiar de prazo legal que muda com a data da consulta. "Quanto faltava
  em X" é um número fixo.
- Toda conta de regra legal mostra o passo e o fundamento num lugar que o
  especialista consiga ler sem abrir código.


---

## 60. Medi o limite com precisão; o gargalo não era o limite (16/12/2026)

**O que eu ia fazer.** Quinze dias depois do §58, o usuário perguntou o que
tinha acontecido. Medi: o Apache continuava com `MaxRequestWorkers 150`,
`Timeout 300` e sem `mod_reqtimeout`, e o aviso de dezembro sairia em uns
dez dias (27/10 às 13h, 26/11 às 13h30 — o cron confere a cada 15 min e
dispara no instante em que a folha carrega). Escrevi a mensagem para o
responsável pelo servidor pedindo os três ajustes, com o limite em primeiro
plano, e dimensionei o número novo com cuidado: 3,6 GB de memória, ~20 MB
por processo do Apache, PHP em LSAPI com processos de ~29 MB — logo, 300.

Tudo isso estava certo. A conclusão não.

**A medição que derrubou o pedido.**

| | Requisições por minuto |
|---|---|
| Pico de um dia comum (09/12, 21h08) | **617** |
| No dia da queda (26/11, 2.397 em 10 min) | **~240** |

O servidor aguenta 617 por minuto sem reclamar e caiu com **menos da
metade**. O limite nunca foi o gargalo, e subi-lo para 300 não teria
evitado nada. Eu ia pedir a coisa errada — com números corretos ao redor,
que é o que torna um pedido desses convincente.

**O que era.** Workers presos em `R` (lendo o pedido), com a coluna
"Pedido" **vazia**: conexões aceitas que nunca enviaram nada. Medido com o
servidor parado (load 0,3): **15 de 150**, SS médio 188 s, maior 337 s.
Metade era varredura de fora (uma faixa dos EUA que fez **4 pedidos em 16
dias** e segurava 7 workers); a outra metade, operadoras brasileiras com
tráfego real — militar cujo celular perde o sinal no meio, some sem avisar,
e o Apache segura o worker até o `Timeout`. Nenhum dos dois se conserta no
app. Com um worker que gira rápido, 617/min passa com folga; com worker
parado 5 minutos, nenhum número de workers salva.

**A regra.** Antes de pedir mais capacidade, medir se a capacidade é o que
falta. A pergunta não é "quantos cabem?", é "por que os que cabem não
giram?". E dimensionar bem o número errado não o torna certo: a precisão do
cálculo ao redor é justamente o que faz ninguém questionar a conclusão.

### O que é nosso, e que eu só medi porque fui procurar o defeito no app

```
170.028 requisições ÷ 5.894 aberturas = 28,8 requisições por abertura
```

Vinte e nove chamadas cada vez que um militar abre o SouPM. O maior
consumidor é o nosso próprio log: **40.102 chamadas para entregar 25.812
registros** — menos de um registro por chamada. A configuração manda juntar
até 50 e enviar a cada 30 s, mas numa sessão de três minutos o relógio
dispara seis vezes e encontra um evento de cada vez. Uma conexão HTTPS
inteira para entregar um evento, 24% de todo o tráfego do app.

E a configuração **existe no painel** (`soupm_config.log`: `lote`,
`intervalo_s`, `ativo`) e **o app não lê nenhum dos três**. Inclusive o
`ativo`: desligar o log pelo painel não desligaria nada. É a regra do
CLAUDE.md ("nada de configuração fixa no app") quebrada num lugar onde
ninguém olhou, e o custo é que ajustar o log exige versão nova.

### O zero falso, de novo, em outra tabela

Para decidir se dava para trocar o push por tópico (que alcança todos) por
envio por token (que permite lote), perguntei quantos ainda estão na 2.1.x.
`soupm_dispositivo` respondeu: **nenhum** — 2.297 na 2.3.0 e 51 na 2.2.0.

É o zero falso do `SOUPM_2_2 §13` com outra roupa: a tabela é preenchida
pelo **registro do aparelho**, que só a 2.2 em diante faz. Quem está em
versão antiga não se registra, então "zero" ali mede o instrumento.

A fonte certa é a loja. Medido no Play Console: de 1.235 aparelhos ativos,
1.164 na 2.3.0 (94%), 8 em 2.1.x e ~59 em 1.0.x/2.0.x. E a pergunta que
fechou foi outra: **esses 67 conseguem entrar?** Em dezembro o log de
acesso registrou **4.395** logins pelo `login.php` e **0** pelo
`loginrh.php`, que é o único caminho das versões antigas. Eles têm o app
instalado, batem na tela de atualização obrigatória e param ali.

**A lição de método:** quando um número vem de uma tabela que o próprio
sistema preenche, a primeira pergunta é *quem escreve aqui, e desde
quando*. E "não aparece" vira "não existe" com uma facilidade que já custou
caro três vezes neste arquivo (§27, §37, §50).

### Dois testes que não testaram nada, no mesmo deploy

- **`php arquivo.php` deu 404 e eu quase li como sucesso.** O `php` no PATH
  do cPanel é o **CGI**, e o cron tem uma guarda `PHP_SAPI !== 'cli'`. O
  teste rodou o caminho de recusa, não o código. O certo é usar o mesmo
  binário do crontab (`/usr/local/bin/php`, esse sim CLI).
- **"Nenhum erro novo no log" não provava nada**, porque o log do cron só
  ganha linha quando há envio: silêncio significava igualmente "rodou e não
  tinha trabalho" e "não rodou". É o batimento do §54 outra vez. A prova
  foi criar um envio para uma matrícula **inexistente**: o cron o processou,
  registrou "1 sem aparelho" e nenhum push saiu — execução provada sem
  incomodar ninguém.

**Regra que fecha as duas:** teste que não pode falhar não é teste. Antes de
aceitar um verde, perguntar o que ele teria feito se estivesse vermelho.

---

## 61. Três instrumentos errados seguidos, e só o terceiro se denunciou

**O dia (16 e 17/12/2026).** A Fase 2 do `docs/CARGA_DO_APP.md` é toda sobre
um número: quantos pedidos e quantas conexões o app custa por abertura. Para
medir isso usei três instrumentos, um depois do outro, e **os três estavam
errados**. Cada um devolveu um número plausível.

| Instrumento | Respondeu | O que ele media de verdade |
|---|---|---|
| `zcat log \| grep -c '/flutter/'` | 28,8 pedidos por abertura | somava a **sonda do próprio servidor** (22.955 das 40.102 chamadas ao `log.php`, 57%) e os robôs |
| `netstat \| grep <ip>.443` | 16 antes, **9** depois | todos os processos do Mac e **todos os sites daquele IP** (operar, intranet, nomear) |
| `lsof -nP -p $PID -iTCP@<ip>` | **97** conexões | sem `-a`, o `lsof` é **OU**: listou os arquivos abertos do processo junto |

**O que me salvou não foi cuidado, foi um número impossível.** 97 conexões
para 16 pedidos não fecha de jeito nenhum, e aí fui olhar o instrumento. O
**9** do netstat, esse, era perfeitamente plausível — e era o número que eu
queria ver. Eu estava a um passo de relatar "−44% de conexões" com um
instrumento que contava o navegador do Mac junto.

**A regra que fica, e que o §53 não dizia:** o §53 ensina a desconfiar quando
a evidência é uma **ausência** ("não apareceu"). Este caso é o contrário e é
mais perigoso: a evidência era uma **confirmação**. Quando a medição concorda
com o que você espera, o instrumento merece o mesmo escrutínio que a
conclusão — porque a conclusão certa não torna a medição certa, e ninguém
confere o que já está do jeito que queria.

**E o que de fato expôs o instrumento ruim foi repetir.** Três amostras do
*mesmo* binário com o netstat deram **9, 15, 15**. Medida que não se repete
não é medida, é uma leitura. Com o instrumento certo (só o processo do app,
só o nosso IP, com `-a`), as três amostras de cada lado foram **16, 16, 16**
antes e **8, 8, 8** depois — estável, e aí o resultado vale.

É o §50 outra vez, pela terceira forma: lá, três amostras que confirmavam
eram "a hipótese se olhando no espelho". Aqui, a primeira amostra que
confirmava quase virou um resultado publicado.

**O detalhe de ferramenta que vale guardar:** `lsof -p X -i Y` **não** é
"conexões do processo X para Y". É "arquivos de X **ou** conexões com Y". A
interseção pede `-a`. A mesma armadilha está em `lsof -u`, `-c` e `-i`
combinados.

### O fecho, no dia seguinte: cortei um dado sem procurar quem o lê

A mesma Fase 2 tirou do log três eventos de muito volume. Dois estavam
certos. O terceiro, `sessao.biometria` (18,5% dos registros), eu cortei
olhando só o volume e o conteúdo — "é quase todo 'o Face ID funcionou', não
ajuda a consertar nada". Verdade, e irrelevante: o painel conta **esse
evento** no funil de adoção, em "Com biometria". Guardando só a falha, aquele
indicador passaria a contar quem tem **problema** com o Face ID em vez de quem
o usa, e cairia de milhares para quase nada **sem dar erro em lugar nenhum**.

É o §52, item 2, ao contrário: lá a regra é *"antes de afirmar um efeito a
partir de um campo, ache quem lê o campo"*. Aqui eu ia **apagar** o campo sem
achar quem o lê. A pergunta é a mesma, e custa dois minutos de `grep` no
repositório do painel — que foi exatamente o que a desfez.

**A regra:** volume alto não quer dizer sem dono. Antes de tirar um evento do
log, procure quem o consome; o painel inteiro existe para ser consumidor. E o
estrago desse tipo de corte é sempre o mesmo deste arquivo: o número fica
menor e plausível, dentro da própria tela que existe para medir.

**E o que me fez olhar não foi revisão: foi o usuário perguntar se aquilo era
profissional.** Eu tinha acabado de relatar o trabalho como pronto, com teste
e commit. A pergunta não apontava defeito nenhum — foi conferir por causa dela
que o defeito apareceu.

### O que a economia de conexões trouxe junto (17/12/2026)

Reusar conexão tem um preço que uma conexão por pedido não tinha: a **corrida
do keep-alive**. O servidor fecha a conexão ociosa no instante em que o cliente
a reusa, e o pedido morre sem receber um byte de resposta:

```
ClientException: Connection closed before full header was received
```

Apareceu no dia seguinte à Fase 2, no simulador, com a conta real. Três coisas
que vale guardar:

- **Dimensionar o `idleTimeout` abaixo do servidor não basta.** O nosso é 4 s
  contra os 5 s do `KeepAliveTimeout` do Apache, e mesmo assim acontece — a
  janela que sobra é o instante entre o cliente decidir escrever e o outro lado
  fechar. Conferido em teste: com um servidor que fecha em 300 ms, o
  `HttpClient` do Dart **reabre sozinho**; o que ele não cobre é a corrida
  apertada.
- **A correção é repetir uma vez**, que é o que todo cliente HTTP maduro faz:
  a resposta não começou, então o servidor não chegou a processar o pedido.
  GET e HEAD sempre; os demais só com a marca de quem os montou, porque emitir
  uma certidão ou pedir o token do aparelho duas vezes é pior que falhar uma
  (o token revoga os outros aparelhos do militar, §55).
- **A repetição tem de morar na camada por onde o app inteiro passa.** Eu a
  escrevi primeiro no `ApiClient` — e ela não alcançava o caso que falhou, que
  era uma das 43 chamadas `http.get` soltas. Foi para o cliente compartilhado,
  que é o único ponto comum do código novo e do legado.

**A medição que sustenta isto**, no mesmo aparelho, pela tabela de erros do
app: 36 aberturas, **1 erro** — e nenhum deles foi "connection closed". Ou
seja, a corrida é rara. O conserto entrou assim mesmo porque custa quinze
linhas e um teste determinístico, e porque "raro" num app de 2.300 aparelhos é
alguém todo dia.
