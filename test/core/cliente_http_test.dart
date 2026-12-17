@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:projetonovo/core/rede/api_client.dart';
import 'package:projetonovo/core/rede/cliente_http.dart';

// Prova, com um servidor HTTP de verdade, o que docs/CARGA_DO_APP.md 2.1 e
// 2.5 prometem. Conexão se conta pela porta de origem do cliente: cada
// conexão TCP tem a sua, então o tamanho do conjunto é o número de conexões.

void main() {
  late HttpServer servidor;
  late Set<int> portas;
  late Uri url;
  Duration demora = Duration.zero;

  setUp(() async {
    portas = {};
    demora = Duration.zero;
    servidor = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${servidor.port}/x');
    unawaited(servidor.forEach((req) async {
      final p = req.connectionInfo?.remotePort;
      if (p != null) portas.add(p);
      await req.drain<void>();
      if (demora > Duration.zero) await Future<void>.delayed(demora);
      req.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write('{"code":1}');
      await req.response.close();
    }));
  });

  tearDown(() async {
    ClienteHttpApp.fechar();
    await servidor.close(force: true);
  });

  test('as chamadas de topo do pacote reusam uma conexão só dentro da zona',
      () async {
    await http.runWithClient(() async {
      for (var i = 0; i < 20; i++) {
        final r = await http.get(url);
        expect(r.statusCode, 200);
      }
    }, ClienteHttpApp.novo);

    expect(portas.length, 1,
        reason: '20 pedidos deviam caber numa conexão (keep-alive aguenta 100)');
  });

  test('sem a zona, cada chamada de topo abre a sua conexão (o de antes)',
      () async {
    for (var i = 0; i < 5; i++) {
      await http.get(url);
    }
    // É o comportamento que a correção substitui: se um dia este teste passar
    // a dar 1, o pacote mudou e o embrulho da zona talvez não seja mais
    // preciso — vale remedir antes de tirar.
    expect(portas.length, 5);
  });

  test('vários ApiClient na mesma zona compartilham a conexão', () async {
    await http.runWithClient(() async {
      for (var i = 0; i < 8; i++) {
        await ApiClient().getJson(url, prefixo: 'TS');
      }
    }, ClienteHttpApp.novo);

    expect(portas.length, 1);
  });

  test('fechar o cliente de um pedido não derruba o cliente compartilhado',
      () async {
    await http.runWithClient(() async {
      final meu = http.Client()..close(); // é o que o http.get faz no fim
      expect(meu, isNotNull);
      final r = await http.get(url);
      expect(r.statusCode, 200, reason: 'o pedido seguinte ainda tem de sair');
    }, ClienteHttpApp.novo);
  });

  test('o pool nasce com limite de conexões e ocioso menor que o do servidor',
      () async {
    await http.runWithClient(() async {
      await http.get(url);
    }, ClienteHttpApp.novo);

    expect(ClienteHttpApp.conexoesPorHost, ClienteHttpApp.conexoesPorHostPadrao);
    // O KeepAliveTimeout do servidor é 5 s (medido em 16/12/2026): guardar a
    // conexão por mais que isso é guardar uma que o outro lado já fechou.
    expect(ClienteHttpApp.ocioso, lessThan(const Duration(seconds: 5)));
  });

  test('o painel ajusta o pool, e valor fora da faixa é ignorado', () async {
    await http.runWithClient(() async => http.get(url), ClienteHttpApp.novo);

    ClienteHttpApp.ajustar(conexoesPorHost: 3, ocioso: const Duration(seconds: 2));
    expect(ClienteHttpApp.conexoesPorHost, 3);
    expect(ClienteHttpApp.ocioso, const Duration(seconds: 2));

    ClienteHttpApp.ajustar(conexoesPorHost: 0, ocioso: const Duration(hours: 1));
    expect(ClienteHttpApp.conexoesPorHost, 3, reason: 'zero não vale');
    expect(ClienteHttpApp.ocioso, const Duration(seconds: 2), reason: 'uma hora não vale');
  });

  test('prazo estourado derruba a conexão em vez de devolvê-la ao pool',
      () async {
    demora = const Duration(milliseconds: 600);

    await http.runWithClient(() async {
      final api = ApiClient(tempoLimite: const Duration(milliseconds: 80));
      await expectLater(
          api.getJson(url, prefixo: 'TS'), throwsA(isA<Object>()));
    }, ClienteHttpApp.novo);

    // Espera a resposta tardia chegar e o socket ser destruído.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(servidor.connectionsInfo().idle, 0,
        reason: 'a conexão do pedido abandonado não pode ficar de pé: '
            'do outro lado ela ocupa um atendimento do Apache até o '
            'Timeout de 300 s (APRENDIZADOS §59)');
  });
  test('conta os pedidos por caminho, para medir o alvo do plano', () async {
    ClienteHttpApp.zerarContagem();
    await http.runWithClient(() async {
      await http.get(url);
      await http.get(url);
      await http.get(Uri.parse('http://127.0.0.1:${servidor.port}/outro.php'));
    }, ClienteHttpApp.novo);

    expect(ClienteHttpApp.pedidos, 3);
    expect(ClienteHttpApp.contagem['x'], 2);
    expect(ClienteHttpApp.contagem['outro.php'], 1);
  });
  test('conexão fechada sem resposta: tenta de novo uma vez, e só uma',
      () async {
    // A corrida do keep-alive: o servidor fecha a conexão ociosa no instante
    // em que o cliente a reusa, e o pedido morre sem receber um byte de
    // resposta ("Connection closed before full header was received"). Com
    // uma conexão por pedido isso não acontecia; reusando, acontece — e o
    // militar via "Não foi possível carregar o contracheque".
    var vezes = 0;
    final s2 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final u2 = Uri.parse('http://127.0.0.1:${s2.port}/y');
    unawaited(s2.forEach((req) async {
      vezes++;
      if (vezes == 1) {
        // Derruba sem responder, como o servidor que fechou a conexão.
        (await req.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      req.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write('{"code":1}');
      await req.response.close();
    }));

    await http.runWithClient(() async {
      final r = await ApiClient().getJson(u2, prefixo: 'TS');
      expect(r, {'code': 1}, reason: 'a segunda tentativa tem de valer');
    }, ClienteHttpApp.novo);

    expect(vezes, 2, reason: 'uma repetição, não mais');
    await s2.close(force: true);
  });

  test('se cair as duas vezes, a falha chega explicada', () async {
    var vezes = 0;
    final s2 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final u2 = Uri.parse('http://127.0.0.1:${s2.port}/z');
    unawaited(s2.forEach((req) async {
      vezes++;
      (await req.response.detachSocket(writeHeaders: false)).destroy();
    }));

    await http.runWithClient(() async {
      await expectLater(ApiClient().getJson(u2, prefixo: 'TS'), throwsA(isA<Object>()));
    }, ClienteHttpApp.novo);

    expect(vezes, 2, reason: 'tentou duas vezes e parou');
    await s2.close(force: true);
  });

  test('quem grava pode recusar a repetição', () async {
    var vezes = 0;
    final s2 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final u2 = Uri.parse('http://127.0.0.1:${s2.port}/w');
    unawaited(s2.forEach((req) async {
      vezes++;
      (await req.response.detachSocket(writeHeaders: false)).destroy();
    }));

    await http.runWithClient(() async {
      await expectLater(
          ApiClient().postJson(u2, prefixo: 'CT', campos: {'a': '1'}, repetir: false),
          throwsA(isA<Object>()));
    }, ClienteHttpApp.novo);

    expect(vezes, 1, reason: 'emitir certidão duas vezes é pior que falhar');
    await s2.close(force: true);
  });
}
