import '../../utils/auth_exception.dart';
import 'registro_log.dart';

/// Registra uma tentativa de entrar no app: o evento `sessao.entrar` do
/// catálogo (SOUPM_2_2 §9.2) e, se falhou, o erro com o código LG-.
///
/// Existe porque, até 09/12/2026, a tela de login só fazia debugPrint: o
/// LG-FUNC de um militar sem lotação ativa aconteceu e o painel não viu
/// nada. Vale antes do login — o log.php aceita registro sem matrícula.
void registrarEntrada({
  required String metodo,
  required String tela,
  AuthException? falha,
}) {
  if (falha == null) {
    registrar('sessao.entrar', dados: {'metodo': metodo});
    return;
  }
  registrar('sessao.entrar',
      resultado: 'falhou', codigo: falha.codigo, dados: {'metodo': metodo});
  registrarErro(falha.paraFalha(), tela: tela);
}
