package seed_test

import (
	"context"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
)

func TestSeedCriaContasEDadosRealistas(t *testing.T) {
	db, _ := testutil.NewDB(t)
	res, err := seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)

	// Contas e senhas documentadas em CREDENCIAIS_TESTE.md.
	for _, c := range seed.Todas() {
		var u model.Usuario
		require.NoError(t, db.Where("login = ?", c.Email).First(&u).Error, c.Email)
		assert.Equal(t, c.Tipo, u.Tipo, c.Email)
		assert.True(t, u.CheckPassword(c.Senha), "senha de %s confere", c.Email)
	}

	var vinculos, colabs int64
	db.Model(&model.TecnicoProdutor{}).Where("tecnico_id = ? AND produtor_id = ?",
		res.Usuarios[seed.Tecnico.Email], res.Usuarios[seed.Produtor1.Email]).Count(&vinculos)
	db.Model(&model.GranjaColaborador{}).Where("usuario_id = ? AND permissao = 'visualizador'",
		res.Usuarios[seed.Visualizadora.Email]).Count(&colabs)
	assert.Equal(t, int64(1), vinculos, "tecnico vinculado ao produtor A")
	assert.Equal(t, int64(1), colabs, "visualizadora na granja de A")

	// Operador com PIN + tablet, e veterinaria habilitada (E2E do P4).
	var pins, tablets int64
	var hab *string
	db.Table("terminal_pins").Where("usuario_id = ?", res.Usuarios[seed.Operador.Email]).Count(&pins)
	db.Table("terminal_dispositivos").Where("chave_hash = ? AND revogado_em IS NULL", auth.HashToken(seed.TerminalChave)).Count(&tablets)
	db.Raw("SELECT habilitacao FROM usuarios WHERE id = ?", res.Usuarios[seed.Veterinaria.Email]).Scan(&hab)
	assert.Equal(t, int64(1), pins, "operador com PIN")
	assert.Equal(t, int64(1), tablets, "tablet cadastrado")
	require.NotNil(t, hab)
	assert.Equal(t, "veterinario", *hab)

	var granjas, galpoesSemGPS int64
	db.Model(&model.Granja{}).Count(&granjas)
	db.Model(&model.Galpao{}).Where("latitude IS NULL OR longitude IS NULL").Count(&galpoesSemGPS)
	assert.Equal(t, int64(2), granjas)
	assert.Zero(t, galpoesSemGPS, "galpoes com GPS")

	// Lote ativo com 20+ dias de registros diarios.
	assert.GreaterOrEqual(t, res.DiasLoteAtivo, 20)
	for _, tabela := range []string{"feed_consumptions", "water_consumptions", "registros_ambientais", "checklists"} {
		var dias int64
		db.Table(tabela).Where("lote_id = ?", res.LoteAtivoA).Distinct("data").Count(&dias)
		assert.GreaterOrEqual(t, dias, int64(20), tabela)
	}
	var mortos, pesagens, itensIndividuais, entregas int64
	db.Model(&model.Mortalidade{}).Where("lote_id = ?", res.LoteAtivoA).Count(&mortos)
	db.Model(&model.Pesagem{}).Where("lote_id = ?", res.LoteAtivoA).Count(&pesagens)
	db.Model(&model.PesagemItem{}).Joins("JOIN pesagens p ON p.id = pesagem_items.pesagem_id").
		Where("p.lote_id = ? AND pesagem_items.quantidade = 1", res.LoteAtivoA).Count(&itensIndividuais)
	db.Model(&model.FeedReceipt{}).Where("lote_id = ?", res.LoteAtivoA).Count(&entregas)
	assert.Greater(t, mortos, int64(10))
	assert.GreaterOrEqual(t, pesagens, int64(3))
	assert.GreaterOrEqual(t, itensIndividuais, int64(150), "pesagens ave a ave")
	assert.GreaterOrEqual(t, entregas, int64(2))

	// Peso medio da ultima pesagem coerente com a idade (~1,0-1,6 kg aos 21-24 dias).
	var p model.Pesagem
	require.NoError(t, db.Where("lote_id = ?", res.LoteAtivoA).Order("data DESC").First(&p).Error)
	assert.InDelta(t, 1300, p.PesoMedio, 400)

	var final model.Lote
	require.NoError(t, db.First(&final, "id = ?", res.LoteFinalA).Error)
	assert.Equal(t, "finalizado", final.Status)
	require.NotNil(t, final.AvesEntregues)
	assert.Less(t, *final.AvesEntregues, final.Quantidade)
	require.NotNil(t, final.PesoEntregueG)
	assert.Greater(t, *final.PesoEntregueG, int64(50_000_000), "peso entregue em gramas")

	// P2-A: o seed exercita as formulas (D22/D24).
	var fe model.LoteFechamento
	require.NoError(t, db.First(&fe, "lote_id = ?", res.LoteFinalA).Error, "snapshot do fechamento")
	assert.InDelta(t, 1250, fe.SobraRacaoKg, 0.001, "sobra de racao no lote finalizado")
	assert.Equal(t, *final.AvesEntregues, fe.AvesEntregues)
	require.NotNil(t, fe.CA)
	assert.InDelta(t, 1.65, *fe.CA, 0.25, "CA oficial realista")
	var sobras int64
	db.Model(&model.FeedReceipt{}).Where("lote_id = ? AND origem = 'sobra_final'", res.LoteFinalA).Count(&sobras)
	assert.Equal(t, int64(1), sobras)

	var comCV int64
	db.Model(&model.Pesagem{}).Where("lote_id = ? AND metodo = 'ave_a_ave' AND cv_pct IS NOT NULL AND uniformidade_pct IS NOT NULL", res.LoteAtivoA).Count(&comCV)
	assert.Equal(t, pesagens, comCV, "todas as pesagens do lote ativo com CV e uniformidade")
	var elim int64
	db.Model(&model.Mortalidade{}).Joins("JOIN causas_mortalidade c ON c.codigo = mortalidades.causa").Where("c.categoria = 'eliminacao'").Count(&elim)
	assert.Greater(t, elim, int64(0), "eliminacoes (refugo) registradas separadamente")

	_, err = seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	assert.ErrorIs(t, err, seed.ErrJaAplicado, "segunda execucao nao duplica")
}

// Onda A: o lote de exemplo tem origens, recebimento e GTA de entrada, e as
// aves do lote sao a soma das origens menos os mortos na chegada (D103/D104).
func TestSeedAlojamentoIntegrado(t *testing.T) {
	db, _ := testutil.NewDB(t)
	res, err := seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)
	var soma, doa, qtd, gtas, vacIncub int
	require.NoError(t, db.Raw(`SELECT COALESCE(sum(quantidade_alojada), 0) FROM lote_origens WHERE lote_id = ?`, res.LoteAtivoA).Row().Scan(&soma))
	require.NoError(t, db.Raw(`SELECT mortos_chegada FROM lote_recebimentos WHERE lote_id = ?`, res.LoteAtivoA).Row().Scan(&doa))
	require.NoError(t, db.Raw(`SELECT quantidade FROM lotes WHERE id = ?`, res.LoteAtivoA).Row().Scan(&qtd))
	require.NoError(t, db.Raw(`SELECT count(*) FROM gtas WHERE lote_id = ? AND direcao = 'entrada' AND data_abate IS NULL`, res.LoteAtivoA).Row().Scan(&gtas))
	require.NoError(t, db.Raw(`SELECT count(*) FROM vacinacoes WHERE lote_id = ? AND local = 'incubatorio' AND lote_origem_id IS NOT NULL`, res.LoteAtivoA).Row().Scan(&vacIncub))
	assert.Equal(t, qtd, soma-doa)
	assert.Equal(t, 1, gtas)
	assert.GreaterOrEqual(t, vacIncub, 2)
}
