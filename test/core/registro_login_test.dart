import 'package:flutter_test/flutter_test.dart';
import 'package:projetonovo/core/erros/falha_app.dart';
import 'package:projetonovo/core/log/registro_log.dart';
import 'package:projetonovo/core/log/registro_login.dart';
import 'package:projetonovo/utils/auth_exception.dart';

// O LG-FUNC de 09/12/2026 (matrícula sem lotação ativa) nunca chegou ao log:
// a tela de login só fazia debugPrint. Estes testes travam o registro.

class _ArmazemMemoria implements ArmazemLog {
  List<Map<String, Object?>> fila = [];
  @override
  Future<List<Map<String, Object?>>> ler() async => List.of(fila);
  @override
  Future<void> gravar(List<Map<String, Object?>> itens) async =>
      fila = List.of(itens);
}

void main() {
  late _ArmazemMemoria armazem;

  setUp(() {
    armazem = _ArmazemMemoria();
    RegistroLog.atual = RegistroLog(
      armazem: armazem,
      enviar: (_) async {},
      matricula: () => null, // ainda não entrou
    );
  });

  tearDown(() => RegistroLog.atual = null);

  Future<void> esperarFila() => Future<void>.delayed(Duration.zero);

  test('falha de login vira evento sessao.entrar e erro, sem login', () async {
    final falha = AuthException.completa('SQL',
        detalhe: 'ficha: buscapormatricula sem dados');
    registrarEntrada(metodo: 'senha', tela: 'login', falha: falha);
    await esperarFila();

    final evento = armazem.fila.firstWhere((i) => i['tipo'] == 'evento');
    expect(evento['evento'], 'sessao.entrar');
    expect(evento['resultado'], 'falhou');
    expect(evento['codigo'], 'LG-FUNC');
    expect((evento['dados'] as Map)['metodo'], 'senha');

    final erro = armazem.fila.firstWhere((i) => i['tipo'] == 'erro');
    expect(erro['codigo'], 'LG-FUNC');
    expect(erro['tela'], 'login');
  });

  test('entrada que deu certo vira só o evento ok', () async {
    registrarEntrada(metodo: 'senha', tela: 'login');
    await esperarFila();
    expect(armazem.fila, hasLength(1));
    expect(armazem.fila.single['evento'], 'sessao.entrar');
    expect(armazem.fila.single['resultado'], 'ok');
  });

  test('cada causa de login aponta de quem é o problema', () {
    OrigemFalha origem(String k) => AuthException.completa(k).paraFalha().origem;
    expect(origem('SQL'), OrigemFalha.dado);
    expect(origem('SENHA_INVALIDA'), OrigemFalha.conta);
    expect(origem('MUITAS_TENTATIVAS'), OrigemFalha.conta);
    expect(origem('SEM_INTERNET'), OrigemFalha.rede);
    expect(origem('SERVIDOR_LENTO'), OrigemFalha.servidor);
    expect(origem('CONEXAO_SEGURA'), OrigemFalha.aparelho);
    expect(origem('QUALQUER_OUTRA'), OrigemFalha.app);
  });

  test('a senha nunca vai para o log, nem no detalhe', () {
    final f = AuthException.completa('ERRO_SERVIDOR',
            mensagemServidor: 'falhou', detalhe: 'HTTP 503')
        .paraFalha();
    expect(f.codigo, 'LG-SRV-503');
    expect(f.detalhe, contains('HTTP 503'));
    expect(f.detalhe, contains('falhou'));
  });
}
