import 'package:flutter/material.dart';

/// Composants communs aux écrans RH et Comptabilité : lisibles du téléphone au grand écran.

const _chiffresAlignes = [FontFeature.tabularFigures()];
const _mois = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];

/// « 1 mars 2026 » à partir d'une date ISO ; rend le texte d'origine s'il n'est pas une date.
String dateLongue(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  return d == null ? '${iso ?? ''}' : '${d.day == 1 ? '1er' : d.day} ${_mois[d.month - 1]} ${d.year}';
}

/// « Mars 2026 » à partir d'une date ISO.
String moisLong(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  if (d == null) return '${iso ?? ''}';
  final nom = _mois[d.month - 1];
  return '${nom[0].toUpperCase()}${nom.substring(1)} ${d.year}';
}

/// Teinte lisible sur fond clair comme sur fond sombre.
Color teinte(BuildContext context, MaterialColor couleur) =>
    Theme.of(context).brightness == Brightness.dark ? couleur.shade300 : couleur.shade700;

/// Liste défilante dont le contenu reste centré et borné sur grand écran.
class PageListe extends StatelessWidget {
  final List<Widget> children;
  final double largeurMax, bas;
  const PageListe({super.key, required this.children, this.largeurMax = 1120, this.bas = 96});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final marge = c.maxWidth >= 700 ? 24.0 : 12.0;
        final cote = c.maxWidth - largeurMax > marge * 2 ? (c.maxWidth - largeurMax) / 2 : marge;
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(cote, marge, cote, bas),
          children: children,
        );
      });
}

/// Autant de colonnes égales que la largeur le permet.
class Grille extends StatelessWidget {
  final List<Widget> children;
  final double largeurMin, espace;
  final int colonnesMax;
  const Grille({super.key, required this.children, this.largeurMin = 340, this.espace = 12, this.colonnesMax = 3});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final colonnes = ((c.maxWidth + espace) / (largeurMin + espace)).floor().clamp(1, colonnesMax);
        final largeur = (c.maxWidth - (colonnes - 1) * espace) / colonnes;
        return Wrap(
          spacing: espace,
          runSpacing: espace,
          children: [for (final enfant in children) SizedBox(width: largeur, child: enfant)],
        );
      });
}

class CarteP extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color? accent;
  final EdgeInsetsGeometry padding;
  const CarteP({super.key, required this.child, this.onTap, this.accent, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: accent?.withValues(alpha: 0.55) ?? scheme.outlineVariant),
      ),
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Grand chiffre clé avec son libellé.
class Indicateur extends StatelessWidget {
  final String libelle, valeur;
  final String? detail;
  final IconData icone;
  final MaterialColor couleur;
  const Indicateur({super.key, required this.libelle, required this.valeur, required this.icone, this.couleur = Colors.teal, this.detail});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ton = teinte(context, couleur);
    return CarteP(
      accent: ton,
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: ton.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
          child: Icon(icone, color: ton),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(libelle, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(valeur,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontFeatures: _chiffresAlignes)),
            ),
            if (detail != null) Text(detail!, style: theme.textTheme.bodySmall),
          ]),
        ),
      ]),
    );
  }
}

/// Libellé à gauche, valeur alignée à droite.
class LigneValeur extends StatelessWidget {
  final String libelle, valeur;
  final bool fort;
  final Color? couleur;
  const LigneValeur(this.libelle, this.valeur, {super.key, this.fort = false, this.couleur});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // La valeur passe à la ligne plutôt que de couper les mots du libellé.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [
        Text(libelle,
            style: TextStyle(
                color: fort ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant,
                fontWeight: fort ? FontWeight.w700 : FontWeight.w400)),
        Text(valeur,
            style: TextStyle(fontWeight: fort ? FontWeight.w800 : FontWeight.w600, color: couleur, fontFeatures: _chiffresAlignes)),
      ]),
    );
  }
}

/// Titre de section, avec un bouton d'action facultatif à droite.
class TitreSection extends StatelessWidget {
  final String titre;
  final String? sousTitre;
  final Widget? action;
  const TitreSection(this.titre, {super.key, this.sousTitre, this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 2, 10),
      child: Row(children: [
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titre, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            if (sousTitre != null)
              Text(sousTitre!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ]),
        ),
        if (action != null) ...[const SizedBox(width: 12), action!],
      ]),
    );
  }
}

/// Bandeau d'information ou d'avertissement.
class Bandeau extends StatelessWidget {
  final String texte;
  final IconData icone;
  final MaterialColor couleur;
  final Widget? action;
  const Bandeau(this.texte, {super.key, this.icone = Icons.info_outline, this.couleur = Colors.blueGrey, this.action});

  @override
  Widget build(BuildContext context) {
    final ton = teinte(context, couleur);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: ton.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(icone, size: 20, color: ton),
        const SizedBox(width: 10),
        Expanded(child: Text(texte)),
        ?action,
      ]),
    );
  }
}
