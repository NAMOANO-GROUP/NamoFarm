function statistiquesCouvees(couvees) {
  const valides = couvees.filter((c) => c.statut !== 'annule');
  const ecloses = valides.filter((c) => c.nb_eclos != null);
  const totalIncubes = valides.reduce((s, c) => s + Number(c.nb_oeufs_incubes || 0), 0);
  const totalEclos = ecloses.reduce((s, c) => s + Number(c.nb_eclos || 0), 0);
  const incubesEclos = ecloses.reduce((s, c) => s + Number(c.nb_oeufs_incubes || 0), 0);
  return {
    totalIncubes,
    totalEclos,
    tauxEclosion: incubesEclos > 0 ? totalEclos / incubesEclos * 100 : null,
  };
}

module.exports = { statistiquesCouvees };
