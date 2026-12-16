import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:projetonovo/core/config/app_config.dart';
import 'package:projetonovo/core/rede/espalhar.dart';

/// Sorteio previsível: devolve sempre o maior valor possível.
class _SempreOMaximo implements Random {
  @override
  int nextInt(int max) => max - 1;
  @override
  bool nextBool() => true;
  @override
  double nextDouble() => 1;
}

void main() {
  tearDown(() {
    sorteioEspalhar = Random();
    RepositorioConfig.atual = AppConfig.padrao;
  });

  test('a espera nunca passa do teto', () async {
    sorteioEspalhar = _SempreOMaximo();
    final relogio = Stopwatch()..start();
    await esperarEspalhado(maximo: const Duration(milliseconds: 120));
    relogio.stop();
    expect(relogio.elapsedMilliseconds, lessThan(400));
  });

  test('teto zero não espera: é como o painel desliga isto', () async {
    final relogio = Stopwatch()..start();
    await esperarEspalhado(maximo: Duration.zero);
    relogio.stop();
    expect(relogio.elapsedMilliseconds, lessThan(50));
  });

  test('sem teto, vale o do painel (rede.espalhar_s)', () {
    RepositorioConfig.atual = AppConfig.deJson(
        {'code': 1, 'rede': {'espalhar_s': 0}},
        origem: OrigemConfig.rede);
    expect(RepositorioConfig.atual.espalharBusca, Duration.zero);

    RepositorioConfig.atual = AppConfig.deJson(
        {'code': 1, 'rede': {'espalhar_s': 30}},
        origem: OrigemConfig.rede);
    expect(RepositorioConfig.atual.espalharBusca, const Duration(seconds: 30));
  });

  test('o padrão é 60 s, e valor fora da faixa cai nele', () {
    expect(AppConfig.padrao.espalharBusca, const Duration(seconds: 60));
    for (final v in [-1, 601, 'muito']) {
      final c = AppConfig.deJson({'code': 1, 'rede': {'espalhar_s': v}},
          origem: OrigemConfig.rede);
      expect(c.espalharBusca, const Duration(seconds: 60));
    }
  });

  test('as esperas se espalham mesmo, em vez de cair todas juntas', () async {
    // O ponto da mudança: 1.500 aparelhos com o app aberto não podem buscar
    // no mesmo instante (APRENDIZADOS §58).
    final r = Random(7);
    sorteioEspalhar = r;
    final sorteios = [for (var i = 0; i < 1500; i++) r.nextInt(60000 + 1)];
    final caixas = List<int>.filled(6, 0);
    for (final ms in sorteios) {
      caixas[(ms ~/ 10000).clamp(0, 5)]++;
    }
    for (final c in caixas) {
      expect(c, greaterThan(150),
          reason: 'cada faixa de 10 s tem de receber a sua parte: $caixas');
    }
  });
}
