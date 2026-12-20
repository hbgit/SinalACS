import 'package:flutter/material.dart';

/// Aviso do limite da cifra local do app do paciente (#136) e das mitigações
/// que a C-10 (#131) entregou: a expiração automática em 30 dias dos eventos
/// locais e a opção "Apagar meus dados".
///
/// Mostrado em "Lembretes" (onde o usuário do pilar A chega), em "Sobre" e em
/// "Meus dados". O texto promete só o que existe: o banco local é cifrado, e
/// isso não protege de quem usa o celular desbloqueado; a mitigação da
/// expiração/eliminação ficou de fora até a C-10 existir. Usa as cores
/// normais do tema; cor clínica não entra aqui.
class LocalProtectionNotice extends StatelessWidget {
  const LocalProtectionNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('local_protection_notice'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Proteção dos dados neste aparelho.',
              style: TextStyle(fontWeight: FontWeight.bold, color: scheme.onSurface),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'O que o SinalACS guarda neste celular fica cifrado. Isso protege '
            'se alguém copiar os arquivos do aparelho, mas não protege de quem '
            'usa o seu celular desbloqueado. Não empreste o celular '
            'desbloqueado. Os eventos locais são apagados sozinhos depois de '
            '30 dias, e a opção "Apagar meus dados" apaga tudo deste aparelho '
            'na hora.',
            style: TextStyle(color: scheme.onSurface),
          ),
        ],
      ),
    );
  }
}
