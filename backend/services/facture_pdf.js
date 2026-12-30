const PDFDocument = require('pdfkit');

// Les polices PDF standard ne connaissent pas les espaces fines : espace ordinaire.
const fcfa = (value) => `${Number(value).toLocaleString('fr-FR', { maximumFractionDigits: 2 }).replace(/\s/g, ' ')} FCFA`;
const dateFr = (value) => String(value).slice(0, 10).split('-').reverse().join('/');

function facturePdf(facture, sortie) {
  const { vendeur = {}, client = {}, lignes = [], mentions = '' } = facture.contenu || {};
  const doc = new PDFDocument({ size: 'A4', margin: 50 });
  doc.pipe(sortie);

  doc.font('Helvetica-Bold').fontSize(16).text(vendeur.raison_sociale || '');
  doc.font('Helvetica').fontSize(9);
  for (const info of [
    vendeur.adresse,
    [vendeur.telephone, vendeur.email].filter(Boolean).join(' - '),
    vendeur.ifu && `IFU : ${vendeur.ifu}`,
    vendeur.rccm && `RCCM : ${vendeur.rccm}`,
    vendeur.regime_imposition && `Régime d'imposition : ${vendeur.regime_imposition}`,
  ]) if (info) doc.text(info);

  doc.moveDown().font('Helvetica-Bold').fontSize(14).text(`FACTURE N° ${facture.numero}`, { align: 'right' });
  doc.font('Helvetica').fontSize(10)
    .text(`Date : ${dateFr(facture.date_facture)}`, { align: 'right' })
    .text(`Échéance : ${dateFr(facture.date_echeance)}`, { align: 'right' });
  if (facture.statut === 'annulee') {
    doc.fillColor('red').font('Helvetica-Bold').fontSize(14)
      .text(`ANNULÉE - ${facture.motif_annulation || ''}`, { align: 'right' }).fillColor('black');
  }
  doc.moveDown().font('Helvetica-Bold').fontSize(10).text('Client');
  doc.font('Helvetica');
  for (const info of [client.nom, client.adresse, client.telephone]) if (info) doc.text(info);

  const colonnes = [[50, 240, 'left'], [295, 50, 'right'], [350, 95, 'right'], [450, 95, 'right']];
  const rangee = (valeurs, gras = false) => {
    doc.font(gras ? 'Helvetica-Bold' : 'Helvetica').fontSize(10);
    const hauteur = Math.max(...valeurs.map((v, i) => doc.heightOfString(v, { width: colonnes[i][1] })));
    if (doc.y + hauteur > doc.page.height - 80) doc.addPage();
    const y = doc.y;
    valeurs.forEach((v, i) => doc.text(v, colonnes[i][0], y, { width: colonnes[i][1], align: colonnes[i][2] }));
    doc.x = 50;
    doc.y = y + hauteur + 6;
  };
  doc.moveDown();
  const ttc = Number(facture.montant_tva) > 0 ? ' TTC' : '';
  rangee(['Désignation', 'Qté', `Prix unitaire${ttc}`, `Montant${ttc}`], true);
  doc.moveTo(50, doc.y - 3).lineTo(545, doc.y - 3).stroke();
  for (const l of lignes) rangee([l.designation, String(l.quantite), fcfa(l.prix_unitaire), fcfa(l.montant)]);
  doc.moveTo(50, doc.y).lineTo(545, doc.y).stroke();
  doc.moveDown(0.5);
  if (Number(facture.montant_tva) > 0) {
    rangee(['', '', 'Total HT', fcfa(facture.total_ht)]);
    rangee(['', '', `TVA ${Number(facture.taux_tva)} %`, fcfa(facture.montant_tva)]);
  }
  rangee(['', '', 'Total à payer', fcfa(facture.total_ttc)], true);
  if (mentions) doc.moveDown().font('Helvetica').fontSize(9).text(mentions, 50, doc.y, { width: 495 });
  doc.end();
}

module.exports = { facturePdf };
