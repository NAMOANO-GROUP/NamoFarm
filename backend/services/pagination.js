// Lecture complète malgré la limite de lignes configurée dans PostgREST.
async function lireToutesPages(construireRequete) {
  const data = [];
  let dernierId = null;
  for (;;) {
    let requete = construireRequete().order('id', { ascending: true }).limit(1000);
    if (dernierId !== null) requete = requete.gt('id', dernierId);
    const page = await requete;
    if (page.error) return { data: null, error: page.error };
    if (!Array.isArray(page.data)) return { data: null, error: { message: 'Réponse de pagination invalide' } };
    if (page.data.length === 0) return { data, error: null };
    const id = page.data[page.data.length - 1]?.id;
    if (id == null || String(id) === String(dernierId)) {
      return { data: null, error: { message: 'Pagination impossible : identifiant manquant ou répété' } };
    }
    data.push(...page.data);
    dernierId = id;
  }
}

module.exports = { lireToutesPages };
