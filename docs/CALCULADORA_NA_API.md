# A calculadora de tempo de serviço vai para a API

> **Decisão do usuário, 30/11/2026:** *"eu quero que nossa calculadora de tempo
> de serviço, o app só exiba. Quem faz os cálculos todos é a API, porque agora
> vamos corrigir muitas coisas e não posso ficar atualizando o app."*
>
> Plano de trabalho, não regra permanente. Quando a migração terminar, este
> arquivo pode sair do CLAUDE.md.

## Por que, com os números medidos em 30/11/2026

Hoje o tempo de serviço é calculado em **três lugares, com regras diferentes**:

| Onde | Quem calcula | Deduz LTIP / deserção / pena? |
|---|---|---|
| Card da Início | app — `hoje − incorporação` + dias do IPER | **não** |
| Tela Tempo de serviço e inatividade | app — `lib/models/inatividade_model.dart` | **não** |
| Certidão de Tempo de Serviço | API — `certidao_dados.php` | **sim** (situações 9, 22, 51) |

Só a certidão segue a regra que o banco define — a mesma que o APRENDIZADOS
§23 já corrigiu uma vez, quando o documento saía com três números diferentes.
O defeito voltou, agora espalhado entre app e API.

**O que isso custa hoje:**

- **38 militares** têm período dedutível (33 LTIP, 1 deserção, 4 pena em regime
  fechado). Para eles o card mostra **mais tempo** do que a certidão — e a
  certidão é o documento que vale.
- **511 militares femininas** em serviço ativo veem a barra do card contra
  `metaDias = 10950`, 30 anos fixos no código. A regra delas é 25.
- A tela de inatividade **pergunta o sexo** ao militar, com padrão masculino,
  em vez de ler do cadastro — o SIGRH tem o campo.

E o custo que motivou a decisão: corrigir qualquer uma dessas regras exige
publicar versão nova nas duas lojas.

## O que torna isto seguro: 42 casos que já existem

`test/inatividade_model_test.dart` tem **42 casos passando**, incluindo
conferências contra a planilha do IPER/DIMIL. Eles são a **especificação
executável** das regras. Portar para PHP e fazer os mesmos 42 passarem é o que
prova que nada mudou de resultado.

**Regra legal que muda sozinha numa migração é o pior defeito possível aqui**
— o militar decide quando pedir a reserva com base nesse número.

## O contrato

Entradas (as 10 de `EntradaInatividade`):

| Campo | Observação |
|---|---|
| `dataIncorporacao` | obrigatória |
| `sexo` | obrigatório — **passa a vir do SIGRH**, não do militar |
| `dataNascimento` | |
| `posto` | |
| `diasServicoMilitarAnterior` | |
| `diasAverbadosCivis` | |
| `diasFuncaoCivil` | |
| `diasAfastamentos` | |
| `incapacidade` | 3 hipóteses |
| `dataReferencia` | |

Saída: o `ResultadoInatividade` de hoje — regime aplicável (direito adquirido,
transição com pedágio, permanente), os `Requisito` e as datas.

## Fases

Cada uma termina com o sistema funcionando e é conferida antes da seguinte.

| Fase | Entrega | Como se prova |
|---|---|---|
| **0** | As 929 linhas de regra portadas para PHP, com os 42 casos | os 42 passam em PHP |
| **1** | `inatividade.php`: POST com as 10 entradas, devolve o resultado | resposta igual à do Dart para os 42 casos |
| **2** | **A trava:** os dois lados rodados com os mesmos casos **e com matrículas reais**, campo a campo | nenhuma diferença; qualquer uma trava a fase |
| **3** | O app chama e exibe; o cálculo local sai | a tela mostra o mesmo de antes, no simulador e em aparelho |
| **4** | Card e certidão passam a beber da mesma fonte | os três números coincidem para os 38 com dedução |

A fase 2 é a razão de o plano existir. Sem ela, isto é uma reescrita de regra
legal no escuro.

## Situação em 09/12/2026

- **Fases 0, 1 e 4 no ar desde 03/12**, sem commit até 09/12; o git da API
  passou a espelhar o servidor no commit `3c32648`. Os 42 casos em PHP
  (`tests/inatividade_test.php`) ficaram só no iMac.
- **Página de conferência:** https://pmrr.online/flutter/sigrh/doc/calculadora.php
  (pública, sem banco, usa a mesma `inatividade_lib.php`).
- **Fase 2, parte sorteada:** 5.000 casos (com as datas de corte de 2019 e
  2021, postos, nascimento, incapacidade e tempos averbados) rodados no Dart
  do app e no PHP da API, 33 campos comparados. **Em UTC, 5.000 de 5.000
  idênticos.**
- **Fase 2, casos reais: falta.** Rodar `api-soupmrr/tools/fase2_calculadora/rodar.sh`
  com o túnel SSH aberto. Ele traz os militares reais (sem matrícula, nome
  nem CPF), roda os reais e 20.000 variações sobre eles, e apaga tudo no fim.

**O que o sorteio achou, e é defeito do app, não da API.** No fuso de
Roraima, 138 dos 5.000 casos diferem em **1 dia** nas datas previstas (e em 18
também nos dias que faltam). Todos têm incorporação em 1985–88 ou 1999–2000,
os anos em que Roraima teve horário de verão. O app soma dias com
`DateTime.add(Duration(days: n))` no fuso do celular: atravessando a troca de
horário, o resultado cai às 23h do dia anterior e a data sai um dia antes. A
API conta dias de calendário e acerta. Em UTC a diferença some — prova de que
a regra é a mesma e de que a causa é o fuso. Ao trocar o cálculo local pela
API (fase 3), essas datas mudam em 1 dia para esse grupo, e a mudança é a
correção.

## Primeira correção de regra pela API (09/12/2026)

O responsável pelos cálculos do IPER conferiu a página e corrigiu os dois
pedágios da transição. Publicado só na API (commits `b68cb6b` e seguinte do
`api-soupmrr`); **o app continua com a conta antiga até a fase 3**.

| | Antes | Agora |
|---|---|---|
| Data em que se mede o que faltava | a da simulação (o pedágio encolhia a cada dia) | **31/12/2021**, fixa |
| Faltante dos 17% | contribuição de hoje | `10.950 (9.125 mulher) − (31/12/2021 − admissão) − averbações` — **descontam as averbações civil, militar e ficta** (IPER). O tempo ficto é campo novo (`dias_tempo_ficto`) |
| Faltante do acréscimo de 4 meses | tempo de serviço militar de hoje | **só o efetivo serviço na PMRR/CBMRR** em 31/12/2021, sem averbação — "na lei anterior era tempo de efetivo serviço na PM e BM de Roraima" |
| Afastamentos no tempo de 31/12/2021 | todos, até os de depois | **só os até 31/12/2021** (campo novo `dias_afastamentos_ate_2021`; sem ele vale o total) |

Exemplo dele: admissão 02/01/2008, homem → faltante **5.837** dias e pedágio
**992** (antes 4.033 e 685). O tempo ficto (`dias_tempo_ficto`) soma também no **tempo de contribuição**,
hoje e em 31/12/2021 (IPER, mesmo dia); não entra no tempo de serviço militar
nem na atividade de natureza militar. **Em aberto:** afastamento que começou antes de
31/12/2021 e terminou depois — a página hoje conta só os concluídos até lá.

Daqui em diante, a comparação da fase 2 (`rodar.sh`) mostra diferença nos
pedágios: é a correção, não defeito. O que ela ainda serve para provar é que
**nenhum outro campo** mudou.

## Decisões já tomadas (30/11/2026)

- **Uma versão do app ainda é necessária** — a que troca o cálculo local pela
  chamada. É a última; depois dela, corrigir regra é só na API.
- **Sem internet a calculadora não funciona.** Hoje ela calcula no aparelho.
  Manter um cálculo local de reserva recriaria o problema de duas
  implementações, que é o que esta migração existe para acabar. A tela passa a
  dizer que precisa de conexão, com código de erro próprio.
- **Sessão própria**, pela regra do CLAUDE.md.

## O que NÃO entra

- Mudar qualquer regra legal durante a migração. Primeiro move-se com o
  resultado idêntico; corrigir vem depois, e aí já é só na API — que é o ponto.
- A interface da tela (2.052 linhas, quase tudo desenho) fica como está.

## Riscos

### A carga no servidor, medida depois do incidente de 26/11

O APRENDIZADOS §58 é de quatro dias antes desta decisão: o aviso do
contracheque trouxe **2.397 pedidos do app em 10 minutos**, o Apache bateu no
`MaxRequestWorkers` e o HTTPS ficou fora por 40 minutos. Como este plano move
cálculo do aparelho para esse mesmo servidor, a carga foi medida antes de
seguir.

Aberturas da tela `rh.tempo_servico`, nos 14 dias até 30/11: **entre 1 e 16 por
dia**, com 13 militares no dia mais movimentado. Em volume, a migração não
chega perto do que derrubou o Apache.

**Mas a tela é interativa**, e é aí que mora o risco: o militar mexe nos campos
e o resultado se refaz. Se cada toque virar um pedido, 16 aberturas viram
centenas de chamadas. Então a regra do desenho é:

- **um pedido por cálculo pedido**, nunca por campo alterado;
- o botão que dispara o cálculo fica desabilitado enquanto o anterior não
  voltou, para o militar impaciente não enfileirar pedidos;
- nada de recalcular ao digitar.

## Riscos

| Risco | Trava |
|---|---|
| O resultado mudar sem ninguém notar | fase 2, campo a campo, com matrícula real |
| Recálculo a cada tecla virar enxurrada de pedidos (§58) | um pedido por cálculo; botão travado enquanto espera |
| A API ficar fora e a tela não explicar | código de erro próprio, no padrão do §31 |
| Aparecer uma quarta implementação | a fase 4 junta card e certidão na mesma fonte |
| A planilha IPER/DIMIL mudar | os 42 casos citam as células; conferir ao atualizar |
