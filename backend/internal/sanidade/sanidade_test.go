package sanidade_test

import (
	"bytes"
	"context"
	"fmt"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	"github.com/FBSNSOUSA/egranja/backend/internal/trilha"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
	"gorm.io/gorm"
)

func d(s string) time.Time {
	t, err := time.Parse("2006-01-02", s)
	if err != nil {
		panic(err)
	}
	return t
}

func ptr[T any](v T) *T { return &v }

// ── Carencia (D26, DOM-013) ─────────────────────────────────────────────

func med(nome string, fim *time.Time, dias int) model.Medicamento {
	return model.Medicamento{ID: uuid.New(), Medicamento: nome, DataInicio: d("2026-03-01"), DataFim: fim, PeriodoCarenciaDias: ptr(dias)}
}

func TestCalcularCarencia(t *testing.T) {
	casos := []struct {
		nome    string
		meds    []model.Medicamento
		abate   string
		em      bool
		quantos int
	}{
		{"liberado antes do abate", []model.Medicamento{med("A", ptr(d("2026-03-10")), 7)}, "2026-03-20", false, 0},
		{"liberacao no proprio dia do abate libera", []model.Medicamento{med("A", ptr(d("2026-03-10")), 10)}, "2026-03-20", false, 0},
		{"liberacao um dia depois do abate bloqueia", []model.Medicamento{med("A", ptr(d("2026-03-10")), 11)}, "2026-03-20", true, 1},
		{"sem data_fim: em tratamento bloqueia", []model.Medicamento{med("A", nil, 3)}, "2026-06-01", true, 1},
		{"carencia zero nunca bloqueia", []model.Medicamento{med("A", nil, 0)}, "2026-03-02", false, 0},
		{"so os que bloqueiam entram na lista", []model.Medicamento{
			med("ok", ptr(d("2026-03-01")), 2), med("bloqueia", ptr(d("2026-03-18")), 5), med("tratando", nil, 1)}, "2026-03-20", true, 2},
		{"hora do abate e ignorada", []model.Medicamento{med("A", ptr(d("2026-03-10")), 10)}, "2026-03-20", false, 0},
	}
	for _, c := range casos {
		t.Run(c.nome, func(t *testing.T) {
			em, lista := sanidade.CalcularCarencia(c.meds, d(c.abate).Add(15*time.Hour))
			assert.Equal(t, c.em, em)
			assert.Len(t, lista, c.quantos)
		})
	}

	_, lista := sanidade.CalcularCarencia([]model.Medicamento{med("A", ptr(d("2026-03-18")), 5), med("B", nil, 2)}, d("2026-03-20"))
	require.Len(t, lista, 2)
	assert.Equal(t, "2026-03-23", lista[0].LiberacaoEm.Format("2006-01-02"))
	assert.False(t, lista[0].EmTratamento)
	assert.Nil(t, lista[1].LiberacaoEm)
	assert.True(t, lista[1].EmTratamento)
}

// ── Visitantes (D62, REQ-006) ───────────────────────────────────────────

func TestMascararDocumento(t *testing.T) {
	assert.Equal(t, "***.***.*89-01", sanidade.MascararDocumento("123.456.789-01"))
	assert.Equal(t, "*******1234", sanidade.MascararDocumento("12345671234"))
	assert.Equal(t, "***.***.*89-01", sanidade.MascararDocumento("***.***.789-01"), "dado ja mascarado fica com 4 visiveis")
	m := sanidade.MascararDocumento("***.***.*89-01")
	assert.Equal(t, m, sanidade.MascararDocumento(m), "idempotente")
	assert.Equal(t, "*2", sanidade.MascararDocumento("12"), "identificador curto nao fica a mostra")
	assert.Equal(t, "", sanidade.MascararDocumento(""))
	assert.NotContains(t, sanidade.MascararDocumento("MG-12.345.678"), "12.345")
}

func TestMascararPlaca(t *testing.T) {
	assert.Equal(t, "****D23", sanidade.MascararPlaca("ABC1D23"))
	assert.Equal(t, "***-*234", sanidade.MascararPlaca("ABC-1234"))
}

func TestAvaliarVisitante48h(t *testing.T) {
	entrada := time.Date(2026, 3, 10, 9, 0, 0, 0, time.UTC)
	casos := []struct {
		nome    string
		contato *time.Time
		alerta  bool
	}{
		{"sem contato informado: sem alerta", nil, false},
		{"contato no dia anterior", ptr(d("2026-03-09")), true},
		{"contato ha 2 dias: ainda dentro da janela", ptr(d("2026-03-08")), true},
		{"contato ha 3 dias: fora da janela", ptr(d("2026-03-07")), false},
		{"contato no mesmo dia", ptr(d("2026-03-10")), true},
	}
	for _, c := range casos {
		t.Run(c.nome, func(t *testing.T) {
			av := sanidade.AvaliarVisitante(entrada, c.contato)
			assert.Equal(t, c.alerta, av.Alerta)
			assert.Equal(t, c.contato != nil, av.Horas != nil)
		})
	}
	// Fim do dia 08 as 23:59:59 -> entrada dia 10 as 09:00 = ~33 h.
	av := sanidade.AvaliarVisitante(entrada, ptr(d("2026-03-08")))
	assert.InDelta(t, 33.0, *av.Horas, 0.1)
}

// ── Biosseguridade ──────────────────────────────────────────────────────

func respostas(conformes int) []sanidade.RespostaBiosseguranca {
	var out []sanidade.RespostaBiosseguranca
	for i, it := range sanidade.ItensBiosseguranca {
		out = append(out, sanidade.RespostaBiosseguranca{Codigo: it.Codigo, Conforme: i < conformes})
	}
	return out
}

func TestCalcularScore(t *testing.T) {
	total := len(sanidade.ItensBiosseguranca)
	c, tot, score, err := sanidade.CalcularScore(respostas(total))
	require.NoError(t, err)
	assert.Equal(t, total, c)
	assert.Equal(t, total, tot)
	assert.Equal(t, 100.0, score)

	_, _, score, err = sanidade.CalcularScore(respostas(0))
	require.NoError(t, err)
	assert.Equal(t, 0.0, score)

	c, _, score, err = sanidade.CalcularScore(respostas(9)) // 9/12 = 75
	require.NoError(t, err)
	assert.Equal(t, 9, c)
	assert.Equal(t, 75.0, score)

	_, _, score, err = sanidade.CalcularScore(respostas(5)) // 5/12 = 41,67
	require.NoError(t, err)
	assert.Equal(t, 41.67, score)

	_, _, _, err = sanidade.CalcularScore(respostas(total)[1:])
	assert.Error(t, err, "item faltando")
	dup := append(respostas(total), respostas(total)[0])
	_, _, _, err = sanidade.CalcularScore(dup)
	assert.Error(t, err, "item repetido")
	desconhecido := append(respostas(total)[1:], sanidade.RespostaBiosseguranca{Codigo: "inventado", Conforme: true})
	_, _, _, err = sanidade.CalcularScore(desconhecido)
	assert.Error(t, err, "item desconhecido")
}

// ── PDF da GTA ──────────────────────────────────────────────────────────

func TestGTAPDF_EstruturaValida(t *testing.T) {
	g := sanidade.GTA{
		ID: uuid.New(), Numero: ptr("GTA-123"), Direcao: sanidade.GTASaida, ProcedenciaNome: "Granja Sao Joao (Concordia/SC)", DestinoNome: "Frigorifico (Seara)",
		Finalidade: "Abate", Especie: "Gallus gallus domesticus", Quantidade: 9800,
		DataEmissao: d("2026-03-18"), DataAbate: ptr(d("2026-03-20")), JustificativaCarencia: ptr("Liberado pelo veterinario (parenteses ) e \\ barra)"),
	}
	pdf := sanidade.GTAPDF(g, "Galpao 1", "Cobb 500")

	assert.True(t, bytes.HasPrefix(pdf, []byte("%PDF-1.4")))
	assert.True(t, bytes.HasSuffix(pdf, []byte("%%EOF\n")))
	for _, trecho := range []string{"GTA-123", "Frigorifico \\(Seara\\)", "9800", "20/03/2026", "car\xeancia", "Cobb 500"} {
		assert.Contains(t, string(pdf), trecho)
	}

	// startxref aponta para a tabela xref e cada offset aponta para "N 0 obj".
	s := string(pdf)
	i := strings.LastIndex(s, "startxref\n")
	require.GreaterOrEqual(t, i, 0)
	off, err := strconv.Atoi(strings.Fields(s[i+len("startxref\n"):])[0])
	require.NoError(t, err)
	assert.True(t, strings.HasPrefix(s[off:], "xref\n"), "startxref aponta para o xref")
	linhas := strings.Split(s[off:], "\n")
	for n := 1; n <= 5; n++ {
		o, err := strconv.Atoi(strings.Fields(linhas[2+n])[0])
		require.NoError(t, err)
		assert.True(t, strings.HasPrefix(s[o:], fmt.Sprintf("%d 0 obj", n)), "offset do objeto %d", n)
	}
}

func TestGTAPDF_AcentosViramLatin1(t *testing.T) {
	pdf := sanidade.PDFTexto("Título", []string{"Ação são João", "emoji 🐔 vira ?"})
	assert.Contains(t, string(pdf), "A\xe7\xe3o s\xe3o Jo\xe3o")
	assert.Contains(t, string(pdf), "emoji ? vira ?")
}

// ── Integracao (Postgres real) ──────────────────────────────────────────

type amb struct {
	db    *gorm.DB
	svc   *sanidade.Service
	notif *sanidade.NotificadorFake
	res   *seed.Resultado
}

func novoAmb(t *testing.T) *amb {
	t.Helper()
	db, _ := testutil.NewDB(t)
	res, err := seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)
	n := &sanidade.NotificadorFake{}
	return &amb{db: db, svc: sanidade.New(db, trilha.New(db, logging.Discard()), n, logging.Discard()), notif: n, res: res}
}

func (a *amb) lote(t *testing.T, id uuid.UUID) *model.Lote {
	var l model.Lote
	require.NoError(t, a.db.Preload("Galpao").First(&l, "id = ?", id).Error)
	return &l
}

func (a *amb) dono(t *testing.T) uuid.UUID { return a.res.Usuarios[seed.Produtor1.Email] }

func TestLoteEmCarencia_BancoReal(t *testing.T) {
	a := novoAmb(t)
	lote := a.lote(t, a.res.LoteAtivoA)
	abate := lote.DataPrevistaAbate

	em, meds, err := a.svc.LoteEmCarencia(context.Background(), lote.ID, abate)
	require.NoError(t, err)
	assert.False(t, em)
	assert.Empty(t, meds)

	// Antibiotico terminou 2 dias antes do abate com 7 dias de carencia.
	m := medIn(abate.AddDate(0, 0, -9), ptr(abate.AddDate(0, 0, -2)), "Enrofloxacina", 7)
	_, err = a.svc.RegistrarMedicamento(context.Background(), lote.ID, m, nil)
	require.NoError(t, err)

	em, meds, err = a.svc.LoteEmCarencia(context.Background(), lote.ID, abate)
	require.NoError(t, err)
	assert.True(t, em)
	require.Len(t, meds, 1)
	assert.Equal(t, "Enrofloxacina", meds[0].Nome)
	assert.Equal(t, abate.AddDate(0, 0, 5).Format("2006-01-02"), meds[0].LiberacaoEm.Format("2006-01-02"))

	// Adiando o abate para depois da liberacao, o lote sai da carencia.
	em, _, err = a.svc.LoteEmCarencia(context.Background(), lote.ID, abate.AddDate(0, 0, 5))
	require.NoError(t, err)
	assert.False(t, em)

	// O registro entrou na trilha na mesma transacao.
	var n int64
	a.db.Model(&model.RastreabilidadeChain{}).Where("lote_id = ? AND evento = 'medicamento'", lote.ID).Count(&n)
	assert.Equal(t, int64(1), n)
}

func saida(qtd int, abate time.Time) sanidade.GTAInput {
	return sanidade.GTAInput{Direcao: sanidade.GTASaida, DestinoNome: "Frigorifico", Quantidade: qtd,
		DataAbate: ptr(abate.Format("2006-01-02"))}
}

func TestRegistrarGTASaida_BloqueioPorCarenciaEJustificativa(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	lote := a.lote(t, a.res.LoteAtivoA)
	abate := lote.DataPrevistaAbate
	m := medIn(abate.AddDate(0, 0, -5), ptr(abate.AddDate(0, 0, -1)), "Amoxicilina", 10)
	_, errMed := a.svc.RegistrarMedicamento(ctx, lote.ID, m, nil)
	require.NoError(t, errMed)

	in := saida(1000, abate)
	_, err := a.svc.RegistrarGTA(ctx, a.dono(t), lote, in)
	var ce *sanidade.CarenciaError
	require.ErrorAs(t, err, &ce)
	assert.Equal(t, "Amoxicilina", ce.Medicamentos[0].Nome)

	in.JustificativaCarencia = ptr("   ")
	_, err = a.svc.RegistrarGTA(ctx, a.dono(t), lote, in)
	assert.ErrorAs(t, err, &ce, "justificativa em branco nao libera")

	in.JustificativaCarencia = ptr("Liberado por laudo do veterinario responsavel")
	g, err := a.svc.RegistrarGTA(ctx, a.dono(t), lote, in)
	require.NoError(t, err)
	require.NotNil(t, g.JustificativaCarencia)
	assert.Equal(t, 1000, g.Quantidade)
	assert.Equal(t, "Gallus gallus domesticus", g.Especie)
	assert.Equal(t, "Abate", g.Finalidade)
	assert.NotEmpty(t, g.ProcedenciaNome, "procedencia da saida e a granja")

	var ev model.RastreabilidadeChain
	require.NoError(t, a.db.Where("lote_id = ? AND evento = 'gta'", lote.ID).First(&ev).Error)
	assert.Contains(t, ev.DadosCanonicos, `"carencia_justificada":true`)
}

func TestRegistrarGTASaida_ExigeAbateEQuantidadeAteVivas(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	lote := a.lote(t, a.res.LoteAtivoA)

	g, err := a.svc.RegistrarGTA(ctx, a.dono(t), lote, saida(1, lote.DataPrevistaAbate))
	require.NoError(t, err)
	assert.Nil(t, g.JustificativaCarencia)

	_, err = a.svc.RegistrarGTA(ctx, a.dono(t), lote, saida(lote.Quantidade+1, lote.DataPrevistaAbate))
	assert.ErrorIs(t, err, sanidade.ErrQuantidadeExcede)

	semAbate := saida(1, lote.DataPrevistaAbate)
	semAbate.DataAbate = nil
	_, err = a.svc.RegistrarGTA(ctx, a.dono(t), lote, semAbate)
	var ve *sanidade.ValidacaoError
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, "data_abate", ve.Campo)

	got, err := a.svc.BuscarGTA(ctx, lote.ID, g.ID)
	require.NoError(t, err)
	assert.Equal(t, g.ID, got.ID)
	_, err = a.svc.BuscarGTA(ctx, a.res.LoteAtivoB, g.ID)
	assert.ErrorIs(t, err, sanidade.ErrNaoEncontrado, "GTA de outro lote nao e encontrada")
}

// D107: a GTA de entrada (pintos) nao tem data de abate nem as regras de
// carencia e de aves vivas; a quantidade e a soma de machos e femeas.
func TestRegistrarGTAEntrada_SemAbateESemCarencia(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	lote := a.lote(t, a.res.LoteAtivoA)
	// Medicamento em tratamento (sem data_fim): bloquearia qualquer saida.
	m := medIn(lote.DataAlojamento, nil, "Enrofloxacina", 7)
	_, errMed := a.svc.RegistrarMedicamento(ctx, lote.ID, m, nil)
	require.NoError(t, errMed)

	in := sanidade.GTAInput{
		Direcao: sanidade.GTAEntrada, Numero: ptr("PR 167292 AF"), ProcedenciaNome: "Seara Alimentos",
		ProcedenciaEstabelecimento: ptr("Incubatório Jacarezinho"), ProcedenciaUF: ptr("pr"),
		DataEmissao: "2026-12-08", Validade: ptr("2026-12-10"), Placa: ptr("ay63679"),
		Machos: ptr(0), Femeas: ptr(lote.Quantidade + 500), // pode passar das alojadas: chegam antes dos DOA
		DataAbate:  ptr("2027-01-20"), // ignorada na entrada
		Vacinacoes: []sanidade.GTAVacinacao{{Vacina: "Marek", Data: "2026-12-08"}},
	}
	g, err := a.svc.RegistrarGTA(ctx, a.dono(t), lote, in)
	require.NoError(t, err)
	assert.Equal(t, sanidade.GTAEntrada, g.Direcao)
	assert.Nil(t, g.DataAbate, "entrada nunca tem data de abate")
	assert.Nil(t, g.JustificativaCarencia)
	assert.Equal(t, lote.Quantidade+500, g.Quantidade)
	assert.Equal(t, "Engorda", g.Finalidade)
	assert.Equal(t, "PR", *g.ProcedenciaUF)
	assert.Equal(t, "AY63679", *g.Placa)
	assert.Equal(t, "2026-12-08", g.DataEmissao.Format("2006-01-02"), "a data de emissao e a informada")
	assert.NotEmpty(t, g.DestinoNome, "destino da entrada e a granja")
	assert.JSONEq(t, `[{"vacina":"Marek","data":"2026-12-08"}]`, string(g.Vacinacoes))

	// Procedencia e obrigatoria; soma divergente e recusada.
	sem := in
	sem.ProcedenciaNome = ""
	_, err = a.svc.RegistrarGTA(ctx, a.dono(t), lote, sem)
	var ve *sanidade.ValidacaoError
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, "procedencia_nome", ve.Campo)
	div := in
	div.Quantidade = 10
	_, err = a.svc.RegistrarGTA(ctx, a.dono(t), lote, div)
	require.ErrorAs(t, err, &ve)
	assert.Equal(t, "quantidade", ve.Campo)

	lista, err := a.svc.ListarGTAs(ctx, lote.ID)
	require.NoError(t, err)
	achou := false
	for _, x := range lista {
		achou = achou || x.ID == g.ID
	}
	assert.True(t, achou, "a GTA de entrada aparece na lista do lote")
}

func TestVacinacao_BaixaDaProgramadaNaMesmaTransacao(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	lote := a.lote(t, a.res.LoteAtivoA)
	hoje := sanidade.Hoje(time.Now())

	prog, err := a.svc.ProgramarVacina(ctx, lote.ID, "Newcastle", hoje)
	require.NoError(t, err)
	outra, err := a.svc.ProgramarVacina(ctx, lote.ID, "Bronquite", hoje)
	require.NoError(t, err)

	v := model.Vacinacao{LoteID: lote.ID, Data: hoje, Vacina: "newcastle"} // caixa diferente
	require.NoError(t, a.svc.RegistrarVacinacao(ctx, &v))

	lista, err := a.svc.ListarProgramadas(ctx, lote.ID)
	require.NoError(t, err)
	status := map[uuid.UUID]string{}
	for _, p := range lista {
		status[p.ID] = p.Status
	}
	assert.Equal(t, "aplicada", status[prog.ID])
	assert.Equal(t, "pendente", status[outra.ID])

	require.NoError(t, a.svc.CancelarProgramada(ctx, lote.ID, outra.ID))
	assert.ErrorIs(t, a.svc.CancelarProgramada(ctx, lote.ID, outra.ID), sanidade.ErrNaoEncontrado, "ja cancelada")
	assert.ErrorIs(t, a.svc.CancelarProgramada(ctx, a.res.LoteAtivoB, prog.ID), sanidade.ErrNaoEncontrado, "de outro lote")
}

func TestLembretesDeVacina(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	lote := a.lote(t, a.res.LoteAtivoA)
	agora := time.Now()
	hoje := sanidade.Hoje(agora)

	_, err := a.svc.ProgramarVacina(ctx, lote.ID, "Hoje", hoje)
	require.NoError(t, err)
	_, err = a.svc.ProgramarVacina(ctx, lote.ID, "Amanha", hoje.AddDate(0, 0, 1))
	require.NoError(t, err)
	_, err = a.svc.ProgramarVacina(ctx, lote.ID, "Atrasada", hoje.AddDate(0, 0, -3))
	require.NoError(t, err)
	_, err = a.svc.ProgramarVacina(ctx, lote.ID, "Daqui a 5 dias", hoje.AddDate(0, 0, 5))
	require.NoError(t, err)
	canc, err := a.svc.ProgramarVacina(ctx, lote.ID, "Cancelada", hoje)
	require.NoError(t, err)
	require.NoError(t, a.svc.CancelarProgramada(ctx, lote.ID, canc.ID))

	n, err := a.svc.EnviarLembretesVacina(ctx, agora)
	require.NoError(t, err)
	assert.Equal(t, 3, n, "hoje, amanha e atrasada; nao a de 5 dias nem a cancelada")
	require.Equal(t, 3, a.notif.Total())

	// Destinatarios: o dono da granja e o tecnico vinculado.
	dest := a.notif.Enviou[0].UsuarioIDs
	assert.Contains(t, dest, a.dono(t))
	assert.Contains(t, dest, a.res.Usuarios[seed.Tecnico.Email])
	assert.Equal(t, sanidade.NotifLembreteVacina, a.notif.Enviou[0].Tipo)

	n, err = a.svc.EnviarLembretesVacina(ctx, agora)
	require.NoError(t, err)
	assert.Equal(t, 0, n, "cada lembrete sai uma unica vez")
	assert.Equal(t, 3, a.notif.Total())

	// Dois dias depois, a de 5 dias entra na janela (vence em 3 dias): ainda nao.
	n, _ = a.svc.EnviarLembretesVacina(ctx, agora.AddDate(0, 0, 2))
	assert.Equal(t, 0, n)
	n, _ = a.svc.EnviarLembretesVacina(ctx, agora.AddDate(0, 0, 4))
	assert.Equal(t, 1, n, "a de 5 dias passa a vencer amanha")
}

func TestLembretes_LoteFinalizadoNaoRecebe(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	_, err := a.svc.ProgramarVacina(ctx, a.res.LoteFinalA, "Tarde demais", sanidade.Hoje(time.Now()))
	require.NoError(t, err)
	n, err := a.svc.EnviarLembretesVacina(ctx, time.Now())
	require.NoError(t, err)
	assert.Equal(t, 0, n)
}

func TestNotificarVisitante48h(t *testing.T) {
	a := novoAmb(t)
	require.NoError(t, a.svc.NotificarVisitante48h(context.Background(), a.res.GranjaA, 30))
	require.Equal(t, 1, a.notif.Total())
	n := a.notif.Enviou[0]
	assert.Equal(t, sanidade.NotifVisitante48h, n.Tipo)
	assert.Contains(t, n.UsuarioIDs, a.dono(t))
	assert.Contains(t, n.Mensagem, "30 h")
}

func TestBiosseguranca_RegistraEListaComScore(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	chk, err := a.svc.RegistrarBiosseguranca(ctx, a.res.GranjaA, a.dono(t), d("2026-03-15"), respostas(9), nil)
	require.NoError(t, err)
	assert.Equal(t, 75.0, chk.Score)
	assert.Equal(t, 9, chk.Conformes)

	_, err = a.svc.RegistrarBiosseguranca(ctx, a.res.GranjaA, a.dono(t), d("2026-03-15"), respostas(3)[:2], nil)
	var eb *sanidade.ErroBiosseguranca
	assert.ErrorAs(t, err, &eb)

	itens, total, err := a.svc.ListarBiosseguranca(ctx, a.res.GranjaA, 1, 10)
	require.NoError(t, err)
	assert.Equal(t, int64(1), total)
	assert.Equal(t, chk.ID, itens[0].ID)
	_, total, _ = a.svc.ListarBiosseguranca(ctx, a.res.GranjaB, 1, 10)
	assert.Equal(t, int64(0), total)
}

// medIn monta o input do medicamento (D121).
func medIn(inicio time.Time, fim *time.Time, nome string, carencia int) sanidade.MedicamentoInput {
	in := sanidade.MedicamentoInput{DataInicio: inicio.Format("2006-01-02"), Medicamento: nome, PeriodoCarenciaDias: &carencia}
	if fim != nil {
		s := fim.Format("2006-01-02")
		in.DataFim = &s
	}
	return in
}
