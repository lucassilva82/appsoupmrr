import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../config/app_config.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Espalhar a busca, não o aviso (docs/CARGA_DO_APP.md 2.2).
//
// Decisão do usuário em 16/12/2026: *"eu quero todo mundo notificado na mesma
// hora, instantaneamente"*. Repartir o envio em grupos chegou a ser feito na
// API e foi desligado no mesmo dia por isso; o código continua lá, com
// `lote_todos.tamanho = 0`, só como rede de segurança.
//
// O que pode ser espalhado é o que vem **depois** do aviso: quando um push
// chega a milhares de aparelhos no mesmo segundo, todos os que estão abertos
// correm ao servidor no mesmo segundo. Foi assim em 26/11 (APRENDIZADOS §58):
// o aviso do contracheque trouxe 2.397 pedidos em 10 minutos.
//
// Então o aviso continua instantâneo e a busca espera um tempo sorteado. O
// militar vê a notificação na hora; a lista por baixo se atualiza sozinha
// logo depois, e quando ele abre a tela ela busca na hora de qualquer jeito,
// sem passar por aqui.
// ─────────────────────────────────────────────────────────────────────────────

/// Sorteio da espera. Trocável nos testes.
@visibleForTesting
Random sorteioEspalhar = Random();

/// Espera um tempo sorteado entre zero e [maximo] antes de ir ao servidor.
///
/// Sem [maximo], vale o que o painel disser (`rede.espalhar_s`, 60 s por
/// padrão). Zero desliga a espera — serve para o painel desligar isto sem
/// versão nova, e para as telas que o militar está olhando, que nunca devem
/// esperar.
Future<void> esperarEspalhado({Duration? maximo}) {
  final teto = maximo ?? RepositorioConfig.atual.espalharBusca;
  if (teto <= Duration.zero) return Future.value();
  final ms = sorteioEspalhar.nextInt(teto.inMilliseconds + 1);
  return Future<void>.delayed(Duration(milliseconds: ms));
}
