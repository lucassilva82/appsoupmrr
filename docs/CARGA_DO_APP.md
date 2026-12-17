# O app não pode derrubar o servidor

> **Decisão do usuário, 16/12/2026:** *"eu quero todo mundo notificado na
> mesma hora, instantaneamente. O servidor aguenta sim, pode tirar isso de
> grupo. (…) Resolve tudo do nosso lado, pra que não tenha esse problema
> mais."*
>
> Plano de trabalho. Sai do CLAUDE.md quando terminar.

## Por que existe

Em 26/11 o aviso do contracheque derrubou o HTTPS por 40 minutos
(APRENDIZADOS §58). A investigação de 16/12 (§60) mostrou que **o volume não
era o problema**, e que a correção que eu ia pedir ao servidor era a errada.

Os números que mandam neste plano, todos medidos em 16/12:

| Medida | Valor |
|---|---|
| Pico de um dia comum (09/12, 21h08) | **617 req/min** |
| No dia da queda | **~240 req/min** |
| Atendimentos simultâneos do Apache | 150 |
| Presos agora, com o servidor parado (load 0,3) | **15**, SS médio 188 s |
| Requisições por abertura do app | **22,5** (ver a correção abaixo) |
| Chamadas ao `log.php` em dezembro | 15.741 do app, 2,65 por abertura |
| Lugares que criam `ApiClient()` | **18** (um pool de conexões cada) |
| Arquivos que usam `package:http` direto | 25, com 43 chamadas soltas |

**Correção de 16/12/2026, ao começar a Fase 2.** A primeira versão desta
tabela dizia 28,8 pedidos por abertura e 40.102 chamadas ao `log.php`. Os dois
números contavam junto o que **não é o app**: a sonda do próprio servidor bate
no `log.php` a cada minuto (22.955 das 40.102, 57%, com user-agent
`SouPMRR-sonda/1.0` e vindas do IP do próprio servidor), e há robôs e
navegadores no meio. Separando pelo user-agent do app (`Dart/3.13`) e contando
só dezembro:

| | Medido |
|---|---|
| Pedidos do app, 1 a 16/12 | 133.586 |
| Aberturas (`app.abrir`) no mesmo período | 5.944 |
| **Pedidos por abertura** | **22,5** |
| `log.php`, só o app | 15.741 — 2,65 por abertura, 11,8% do tráfego |

É o §53 outra vez: o instrumento respondeu com exatidão a uma pergunta que não
era a nossa. A direção não muda — o log continua sendo o endpoint mais chamado
do app —, mas o tamanho sim, e é por este número que a Fase 2 vai ser medida.

Por endereço, pedidos do app por abertura (mesmo período):

| Endpoint | /abertura | | Endpoint | /abertura |
|---|---|---|---|---|
| `log.php` | 2,65 | | `buscapormatricula.php` | 0,95 |
| `exibecontracheque_new.php` | 2,53 | | `buscasituacaofuncional.php` | 0,95 |
| `app_config.php` | 2,13 | | `comunicados.php` | 0,93 |
| `listamesescontracheque_new.php` | 2,05 | | `status_email.php` | 0,93 |
| `listamesescontracheque.php` | 2,05 | | `login.php` | 0,67 |
| `buscaplanodeferias.php` | 1,69 | | `dispositivo.php` | 0,66 |
| `listar_policial_iper.php` | 1,49 | | os demais | 0,30 |
| `pendencias.php` | 1,42 | | | |
| `carreira.php` | 0,98 | | | |

**O diagnóstico:** o servidor não cai por volume. Cai porque conexão morta
(celular que perde o sinal, varredura de fora) ocupa um dos 150 atendimentos
até o `Timeout` de 300 s — e o app cria conexão demais, porque cada tela abre
as suas.

O futuro torna isto urgente: escalas, missões, boletim e contracheque
multiplicam os avisos, e cada aviso multiplica por 29.

## O que NÃO é a solução

- **Repartir o push em grupos.** Foi implementado, testado e ligado em
  16/12, e **desligado no mesmo dia** por decisão do usuário: o aviso tem de
  ser instantâneo, e repartir não escala para quatro tipos de aviso. O código
  continua no `envio_push.php`, com `lote_todos.tamanho = 0`, como rede de
  segurança se um dia for preciso.
- **Aumentar `MaxRequestWorkers`.** A medição não sustenta: o servidor
  aguenta 617/min e caiu com 240. Mais atendimentos presos continuam presos.

## O que é

### Fase 1 — API (sem versão nova do app)

| # | O quê | Compra |
|---|---|---|
| 1.1 | **Feita (17/12).** `contracheque_meses.php` no lugar de `listamesescontracheque.php` + `_new.php`, que o app chamava **os dois** (13.416 e 13.433 em dezembro) | −1 pedido por abertura, medido: 16 → 15. Exigiu versão nova do app também, ver abaixo |
| 1.2 | Cache de verdade no `app_config.php`: hoje 8.754 respostas com corpo inteiro contra 5.090 com 304 | −63% do corpo trafegado |

**O que a 1.1 exige, medido em 17/12/2026 — e o atalho que NÃO funciona.**
Para o ano corrente, uma das duas chamadas é lixo garantido: as fontes são
`contracheque2023cabecalho` (a antiga) e `public.vw_cc_novo_1` (a nova), e
elas cobrem anos diferentes:

| Fonte | Anos que tem | Meses de 2025 |
|---|---|---|
| antiga (`contracheque2023cabecalho`) | 2023, 2024, 2025 | **1 a 7** |
| nova (`vw_cc_novo_1`) | 2025, 2026 | **agosto a dezembro** |

Em 2026 a antiga responde **zero**, sempre — o app gasta um pedido por
abertura para receber uma lista vazia. (Isso ficou escondido por um
`debugPrint` que imprimia o **total da lista** nas duas fontes, então a antiga
vazia saía como "12", igual à nova, e parecia que as duas traziam a mesma
coisa. Corrigido.)

O atalho tentador é *"só chama a antiga se a nova vier vazia"*. **Ele quebra o
contracheque de 2025**: naquele ano as duas não se sobrepõem, se completam — a
troca de sistema foi em agosto. A nova responderia agosto–dezembro, a antiga
nunca seria chamada, e o militar perderia **janeiro a julho** sem erro nenhum.

Então a regra é por ano, e o ano **muda sozinho** (em 2027 a antiga nunca mais
terá nada). Cravar isso no app é o que o CLAUDE.md proíbe. O certo é a API
unificar — e, como o app atual chama os dois endpoints, aproveitar isso pede
versão nova do app de qualquer forma.

### Fase 2 — App (uma versão, com os 62 commits já represados)

**Feita em 16/12/2026.** O que cada item entregou:

| # | O quê | Como ficou |
|---|---|---|
| 2.1 | **Um cliente HTTP só**, compartilhado. Eram 18 `ApiClient` + 43 chamadas soltas, cada um com pool próprio | O `main` roda o app dentro de `http.runWithClient`, então todo `http.Client()` — o do `ApiClient` e o que as funções de topo do pacote criam por baixo — vem do `ClienteHttpApp` e aponta para o mesmo `HttpClient`. As 43 chamadas soltas não precisaram ser reescritas |
| 2.2 | **Espalhar a busca, não o aviso** | O push silencioso de configuração espera de 0 a 60 s antes de reler o `app_config`. O aviso continua instantâneo |
| 2.3 | `log.php`: menos chamadas | Relógio de 30 s → 180 s; `tela.abrir` e `comunicado.popup_fechar` só viram passo do erro; a abertura só manda com mais de um registro na fila |
| 2.4 | Ler do painel `lote`, `intervalo_s`, `ativo` e as listas de eventos | `ConfigLog`, mais `rede.conexoes`, `rede.ocioso_s` e `rede.espalhar_s`. É a última versão necessária para mexer no log |
| 2.5 | Fechar o socket no timeout | O pedido abandonado é encadeado a um descarte que tira o socket do pool e o destrói, em vez de deixá-lo aberto até o `Timeout` de 300 s do servidor |

**Quanto o limite de conexões rende, medido em 17/12/2026** (mesmo aparelho,
mesma conta, três aberturas de cada):

| Limite por host | Conexões numa abertura |
|---|---|
| sem a mudança (uma por pedido) | 16 |
| 6 (o padrão de hoje) | 8 |
| 3 | **5** |

O limite sai do painel (`rede.conexoes`), então **dá para ajustar sem versão
nova e medir com a tropa**, que é a medição que vale. Fica em 6 porque o custo
de 3 — quanto a abertura demora mais — não foi medido aqui: o `ms` do evento
`app.abrir` só cobre até o primeiro quadro, e os cards buscam depois.

**O pool foi dimensionado pelo que o servidor manda**, medido no `httpd.conf`
em 16/12/2026: `KeepAliveTimeout 5`, `MaxKeepAliveRequests 100`. Daí 6
conexões por host e **4 s de ocioso** — abaixo dos 5 s do servidor, porque
guardar a conexão por mais tempo que ele é guardar uma que o outro lado já
fechou, e o pedido seguinte falha ou gasta um ida e volta para descobrir. O
padrão do `dart:io` é 15 s, três vezes o do servidor.

**Como se prova:** `test/core/cliente_http_test.dart` sobe um servidor HTTP de
verdade e conta conexões pela porta de origem do cliente — 20 pedidos numa
conexão só dentro da zona contra 5 em 5 fora dela —, e o teste do prazo foi
conferido falhando sem a correção. `test/core/registro_log_test.dart` e
`test/core/espalhar_test.dart` cobrem 2.2, 2.3 e 2.4.

**O que ficou de fora, com motivo.** O `bindUser` do mesmo `onMessage` não
espera: com a fonte de avisos em `firestore`, que é a de produção, o stream já
está ligado e a chamada volta sem tocar na rede; quando a fonte virar `api`
ela passa a alimentar o banner que o militar vê com o app aberto (no iOS o
banner do sistema não aparece em primeiro plano), e atrasar o que ele está
olhando é o oposto do que isto quer. Decidir junto com o corte da fonte.

### Fase 3 — Painel · **feita em 16/12/2026**

| # | O quê | Situação |
|---|---|---|
| 3.1 | A sonda da API mede os atendimentos presos (`whm-server-status`, a cada minuto) e grava ocupados, presos, teto e SS em `soupm_saude.medidas` | pronta |
| 3.2 | O mapa de conexões mostra ocupados, presos e teto; a regra de alerta "Atendimentos presos no Apache" avisa no sino, com limite e janela **editáveis na tela** | pronta |
| 3.3 | O contador "abriram" do envio, contado do evento `push.abrir` — o envio por tópico não deixa linha por aparelho, e a coluna `abertos` nunca foi escrita por ninguém | pronta |

**Onde o código está:** `api-soupmrr/sigrh/cron/sonda.php` (tipo de sonda `apache`) e, no painel,
`app/Helpers/Alertas.php` (métrica `presos`), `app/Helpers/PushAbertos.php` e as telas Painel, Alertas, Bancos e
conexões e Notificações.

**O que falta, e é do usuário:** publicar a sonda, rodar os dois SQL na ordem (`api-soupmrr/sql/2026-12-16_soupm_saude_apache.sql`
e depois `painelsoupmrr/database/producao/2026-12-16_apache_e_alerta_presos.sql`), rodar o segundo de novo uns minutos
depois — o `SELECT` do fim é a prova positiva de que o cron rodou — e calibrar o limite com o que a sonda juntar. O
roteiro está no `painelsoupmrr/docs/PENDENCIAS_USUARIO.md`, seção de 16/12/2026.

**O limite começa em 40 presos (média de 10 minutos), e o porquê:** 15 é a linha de base medida com o servidor parado,
149 foi o incidente, 150 é o teto. 40 é 2,7× a base e ainda deixa 110 atendimentos livres. Não é palpite nem é
definitivo: a tela Alertas mostra, ao lado do campo, o maior e a média que a sonda já mediu em 24 h, 7 e 30 dias.

## O que fica com o responsável pelo servidor

Fora do nosso alcance, e **é o único item que resolve na raiz**: instalar o
`mod_reqtimeout` e baixar o `Timeout` de 300 para 60–120. Custa zero, é
configuração, e vale para todos os tipos de aviso de uma vez.

A evidência que sustenta o pedido, de 16/12: **15 dos 150 atendimentos
presos com o servidor parado**, 7 deles de um endereço dos EUA que fez
**4 pedidos em 16 dias**.

Sem isso, as fases acima dão folga, mas uma conexão morta continua custando
5 minutos de um atendimento.

**Decisão do usuário, 17/12/2026: não pedir nada ao servidor por enquanto.**
*"Deixa assim mesmo. Caso dê problema novamente a gente mexe no servidor."*
A mensagem ao responsável está escrita e medida; fica guardada, e só sai se
acontecer de novo. **Isto não é pendência esquecida — é escolha, com autor e
data.** Quem reabrir o assunto por achar que ficou solto está desfazendo uma
decisão, não corrigindo um descuido.

O que a decisão aceita, dito claro: o próximo aviso do contracheque sai por
volta de **26/12**, e a Fase 2 não estará publicada até lá. O servidor chega
nesse dia com a compressão (Fase 1) e com o alerta do painel (Fase 3, se a
sonda estiver publicada), mas com o `Timeout` ainda em 300 s.

## O que a Fase 2 mudou, medido

Mesmo aparelho, mesma conta real em produção, mesma abertura, **três amostras
de cada**, com o binário de antes (`21a5c55`) e o de depois (`622c808`):

| | Antes | Depois |
|---|---|---|
| **Conexões TCP do app para `pmrr.online:443`** | 16, 16, 16 | **8, 8, 8** |
| Pedidos na mesma abertura | ~17 | 16 (14 nossos + 2 do Operar) |

**Metade das conexões**, que é o que ocupa atendimento do Apache — e era um
pedido por conexão antes, porque nada era reusado. É esta a linha que o §60
mandava atacar.

### O alvo de "menos de 8 pedidos por abertura" não foi alcançado, e não é
### a Fase 2 que o alcança

Medido no aparelho, uma abertura já logada custa 14 pedidos ao nosso
servidor, e quase todos têm dono:

| Pedido | Para quê |
|---|---|
| `app_config.php` ×2 | um público (antes do login, para a versão mínima) e um do militar |
| `buscapormatricula` + `buscasituacaofuncional` | a ficha, atualizada em segundo plano (APRENDIZADOS §39) |
| `listamesescontracheque` + `_new` | **a mesma coisa, duas vezes** — é a Fase 1.1, da API |
| `exibecontracheque_new` | card do contracheque |
| `listar_policial_iper` | card do tempo de serviço |
| `buscaplanodeferias` | card das férias |
| `carreira.php` | card da carreira |
| `comunicados.php` | carrossel de comunicados |
| `pendencias.php` | "Suas pendências" |
| `status_email.php` | pendência de e-mail não confirmado |
| `log.php` | o log (era 2,65 na média de dezembro) |

**Um corte foi desfeito, e vale registrar por quê.** `sessao.biometria` era
18,5% dos registros e entrou na lista dos que só viram linha quando falham.
Era o corte errado: o painel conta **esse evento** no funil de adoção ("Com
biometria", em `Indicadores.php`), então guardar só a falha faria o indicador
passar a contar quem tem **problema** com o Face ID em vez de quem o usa — e
cair sem dar erro nenhum. Antes de cortar um evento do log, procure quem o lê
no painel: volume alto não quer dizer sem dono. Conferidos um a um,
`tela.abrir` e `comunicado.popup_fechar` não alimentam indicador nenhum, e
esses continuam cortados.

Tirando a duplicata do contracheque, **são sete cards da Início, cada um com
a sua busca**. Chegar a 8 exige juntá-las num endpoint de resumo da Início —
mudança de API e de produto, não listada em 2.1–2.5. Fica como proposta, com
o número que a sustenta: sete pedidos virariam um.

## Como medir se funcionou

Antes e depois, no mesmo formato, para a comparação não depender de memória:

```
# requisições por abertura
zcat ~/logs/pmrr.online-ssl_log-<Mes>-2026.gz | grep -cE '(GET|POST) /flutter/'
# ÷ aberturas: SELECT count(*) FROM soupm_evento WHERE evento='app.abrir' AND ...

# atendimentos presos (rodar durante um envio para todos)
curl -s 'http://127.0.0.1/whm-server-status' | tr -d '\n' \
 | sed -e 's/<tr[^>]*>/\n/g' -e 's/<\/td>/|/g' -e 's/<[^>]*>//g' \
 | awk -F'|' 'NF>12 && $4 ~ /^ *R *$/ {n++; s=$6+0; if(s>max) max=s; t+=s} \
     END {printf "%d em R | SS medio %.0f s | maior %.0f s\n", n, (n?t/n:0), max}'
```

Alvo: **menos de 8 requisições por abertura** e nenhum pico de atendimentos
presos durante um envio para toda a tropa.

### O que a Fase 1.1 entregou, medido (17/12/2026)

Mesmo aparelho, mesma conta real em produção, contador do app:

| | Pedidos numa abertura | Conexões |
|---|---|---|
| Fase 2 (16/12) | 16 | 8 |
| Fase 1.1 (17/12) | **15** | 8 |

O endpoint novo aparece uma vez; os dois antigos sumiram. A conexão não muda
porque elas já eram reusadas — a unificação corta pedido, não conexão.

**O que o endpoint resolveu, e que o app não podia resolver:** a regra de qual
fonte responde por qual ano. Em 2026 a fonte antiga devolve zero, sempre; em
2025 as duas **se completam** (a antiga tem janeiro a julho, a nova de agosto
em diante). Conferido na tela, com a conta real: 2026 lista só tipo B, 2025
lista os dois, e um contracheque de janeiro de 2025 (fonte antiga) abre
inteiro.

**Dois defeitos que esta fase expôs, os dois registrados no APRENDIZADOS:**

- **A corrida do keep-alive** (§61). Reusar conexão trouxe
  `Connection closed before full header was received` — o servidor fecha a
  ociosa no instante em que o cliente a reusa. Corrigido no cliente
  compartilhado, que repete uma vez: GET e HEAD sempre, POST só com a marca de
  quem o montou.
- **O nome da coluna adivinhado** (§57). O endpoint lia o CPF por
  `WHERE matricula::text = :m`, e a coluna é `poli_mili_matricula`. Todo pedido
  respondia `CC-ERRO-SERVIDOR`, e o teste HTTP do deploy não pegou porque ele
  parava em `SESSAO_INVALIDA`, antes da consulta.

**Cuidado com os dois comandos acima: eles contam a mais.** O `grep` por
`/flutter/` soma a sonda do próprio servidor e os robôs — foi assim que este
plano nasceu dizendo 28,8. Para contar só o app, filtre o user-agent:

```
zcat ~/logs/pmrr.online-ssl_log-<Mes>-2026.gz \
 | grep 'Dart/3' | grep '/<Mes>/2026' | grep -cE '"(GET|POST) /flutter/'
```

E **conexões**, que é o que de fato prende atendimento, não se contam no log
de acesso. No aparelho, com o app rodando no simulador:

```
# so o processo do app, so o nosso IP; o -a e obrigatorio (sem ele lsof e OU)
for PID in $(pgrep -f '/Runner$'); do
  lsof -nP -a -p "$PID" -iTCP@108.174.149.220
done | awk 'NR>1 {print $9}' | sed 's/->.*//' | sort -u | wc -l
```

Em debug o próprio app conta os pedidos: o resumo por caminho sai no console
(`[REDE] pedidos desta abertura: N`) quando o app vai para o fundo.
