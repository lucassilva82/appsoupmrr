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
| Requisições por abertura do app | **28,8** |
| Chamadas ao `log.php` em dezembro | 40.102, para 25.812 registros |
| Lugares que criam `ApiClient()` | **18** (um pool de conexões cada) |
| Arquivos que usam `package:http` direto | 25, com 43 chamadas soltas |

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
| 1.1 | Unificar `listamesescontracheque.php` e `listamesescontracheque_new.php`, que o app chama **os dois** (13.416 e 13.433 em dezembro) | −1 chamada por abertura, sem tocar no app |
| 1.2 | Cache de verdade no `app_config.php`: hoje 8.754 respostas com corpo inteiro contra 5.090 com 304 | −63% do corpo trafegado |

### Fase 2 — App (uma versão, com os 62 commits já represados)

| # | O quê | Compra |
|---|---|---|
| 2.1 | **Um cliente HTTP só**, compartilhado. Hoje são 18 `ApiClient` + 43 chamadas soltas, cada um com pool próprio | as 29 requisições passam a viajar em 1–2 conexões reusadas em vez de abrir dezenas |
| 2.2 | **Espalhar a busca, não o aviso**: ao receber push, esperar um tempo aleatório de 0–60 s antes de buscar os dados | push instantâneo (o que o usuário quer) **com** carga distribuída |
| 2.3 | `log.php`: de 6,8 chamadas por abertura para 1 | −24% de todo o tráfego do app |
| 2.4 | Ler do painel `lote`, `intervalo_s`, `ativo` e a lista de eventos que não viram linha — hoje a chave existe em `soupm_config` e **o app ignora os três** | última versão necessária para mexer no log |
| 2.5 | Fechar o socket no timeout: `.timeout()` do Dart abandona o Future sem fechar a conexão | menos conexão órfã por falha |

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
