package operacional

import (
	"bytes"
	"encoding/binary"
	"hash/crc32"
	"image"
	"image/jpeg"
	"image/png"
	"io/fs"
	"regexp"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai/mock"
	"github.com/FBSNSOUSA/egranja/backend/migrations"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

var refTeste = ReferenciaDocumento{
	Hoje:       time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC),
	Alojamento: time.Date(2026, 11, 20, 0, 0, 0, 0, time.UTC),
	AvesLote:   20000,
}

var causasFoto = append(causasTeste, CausaVoz{"Refugo", "Refugo"})

func TestLerData(t *testing.T) {
	hoje := refTeste.Hoje
	casos := map[string]string{
		"2026-12-01": "2026-12-01",
		"01/12/2026": "2026-12-01",
		"1/12/26":    "2026-12-01",
		"05/12":      "2026-12-05",
		"25/12":      "2025-12-25", // sem ano e no futuro: ano anterior
		"hoje":       "2026-12-08",
		"Ontem":      "2026-12-07",
	}
	for in, want := range casos {
		d, ok := lerData(in, hoje)
		assert.True(t, ok, in)
		assert.Equal(t, want, d.Format(layoutData), in)
	}
	for _, in := range []string{"", "31/02", "amanha cedo", "13/13"} {
		d, ok := lerData(in, hoje)
		assert.False(t, ok, in)
		assert.Equal(t, hoje, d, in)
	}
}

func TestInterpretarLeitura_PesagemDoMock(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocPesagemSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocPesagem, l.Tipo)
	assert.False(t, l.TipoConfira)
	assert.True(t, l.Legivel)
	assert.Equal(t, "2026-12-08", l.Pesagem.Data)
	assert.Len(t, l.Pesagem.PesosG, 8)
	assert.Equal(t, []int{6}, l.Pesagem.PesosConfira, "o peso duvidoso da IA vai para conferir")
	assert.Empty(t, l.Mortalidades)
	assert.Empty(t, l.Recebimentos)
}

func TestInterpretarLeitura_PesosEmKgEForaDeFaixa(t *testing.T) {
	txt := "Aqui esta:\n```json\n" + `{"tipo":"pesagem","certeza_tipo":"alta","legivel":true,
	 "pesagem":{"data":"03/12","unidade":"","pesos":[2450,"2,38",9000,0,"x",2510],"grupos":[{"quantidade":10,"peso_total":24000},{"quantidade":0,"peso_medio":2000}]}}` + "\n```"
	l, err := InterpretarLeituraIA(txt, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, "2026-12-03", l.Pesagem.Data)
	assert.Empty(t, l.Pesagem.Confira)
	// 0 e "x" sao descartados; "2,38" vira 2380 g (suspeito); 9000 g fora da faixa.
	assert.Equal(t, []float64{2450, 2380, 9000, 2510}, l.Pesagem.PesosG)
	assert.Equal(t, []int{1, 2}, l.Pesagem.PesosConfira)
	require.Len(t, l.Pesagem.Grupos, 1)
	assert.Equal(t, GrupoLido{Quantidade: 10, PesoMedioG: 2400, PesoTotalG: 24000}, l.Pesagem.Grupos[0])

	kg := `{"tipo":"pesagem","certeza_tipo":"alta","pesagem":{"unidade":"kg","pesos":[2.45,2.5]}}`
	l, err = InterpretarLeituraIA(kg, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, []float64{2450, 2500}, l.Pesagem.PesosG)
	assert.Empty(t, l.Pesagem.PesosConfira, "unidade kg declarada nao e suspeita")
	assert.Equal(t, []string{"data"}, l.Pesagem.Confira, "sem data: usa hoje e pede conferencia")

	// "kg" declarado, mas o numero ja esta em gramas: fica em gramas e pede conferencia.
	kgG := `{"tipo":"pesagem","certeza_tipo":"alta","pesagem":{"data":"hoje","unidade":"kg","pesos":[2450,2.4]}}`
	l, err = InterpretarLeituraIA(kgG, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, []float64{2450, 2400}, l.Pesagem.PesosG)
	assert.Equal(t, []int{0}, l.Pesagem.PesosConfira)
}

func TestInterpretarLeitura_Mortalidade(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocMortalidadeSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMortalidade, l.Tipo)
	require.Len(t, l.Mortalidades, 2)
	assert.Equal(t, MortalidadeLida{Data: "2026-12-07", Quantidade: 3, Causa: "Ascite", Grupo: "natural", TipoBaixa: "natural", Confira: []string{}}, l.Mortalidades[0])
	assert.Equal(t, "Refugo", l.Mortalidades[1].Causa)
	assert.Equal(t, "refugo_caquetico", l.Mortalidades[1].Grupo, "refugo vai para a linha de refugos/caqueticos (D110)")
	assert.Equal(t, "eliminado", l.Mortalidades[1].TipoBaixa)
	assert.Equal(t, []string{"quantidade"}, l.Mortalidades[1].Confira)

	txt := `{"tipo":"mortalidade","certeza_tipo":"alta","mortalidades":[
	  {"data":"10/11","quantidade":4,"causa":"calor forte"},
	  {"data":"2026-12-20","quantidade":15},
	  {"data":"05/12","quantidade":-1},
	  {"data":"05/12","quantidade":2.5}]}`
	l, err = InterpretarLeituraIA(txt, refTeste, causasFoto)
	require.NoError(t, err)
	require.Len(t, l.Mortalidades, 3, "quantidade negativa e descartada")
	m := l.Mortalidades[0]
	assert.Equal(t, "Indefinida", m.Causa)
	assert.Equal(t, "calor forte", m.CausaLida)
	assert.ElementsMatch(t, []string{"data", "causa"}, m.Confira, "antes do alojamento e causa fora da lista")
	assert.Equal(t, []string{"data"}, l.Mortalidades[1].Confira, "data futura")
	assert.Equal(t, 3, l.Mortalidades[2].Quantidade)
	assert.Equal(t, []string{"quantidade"}, l.Mortalidades[2].Confira, "quantidade fracionada")

	// Cada linha cabe no lote, mas a soma passa das aves alojadas: todas pedem conferencia.
	soma := `{"tipo":"mortalidade","certeza_tipo":"alta","mortalidades":[
	  {"data":"05/12","quantidade":12000},{"data":"06/12","quantidade":9000}]}`
	l, err = InterpretarLeituraIA(soma, refTeste, causasFoto)
	require.NoError(t, err)
	for _, m := range l.Mortalidades {
		assert.Equal(t, []string{"quantidade"}, m.Confira)
	}
}

// Toda fase que o normalizador devolve existe em tipos_racao (o sync recusa
// outro nome e o usuario veria "salvo" antes da recusa).
func TestFasesRacaoExistemNoSeed(t *testing.T) {
	sqlSeed, err := fs.ReadFile(migrations.FS, "000002_dados_referencia.up.sql")
	require.NoError(t, err)
	bloco := regexp.MustCompile(`(?s)INSERT INTO tipos_racao[^;]*;`).FindString(string(sqlSeed))
	require.NotEmpty(t, bloco)
	seed := map[string]bool{}
	for _, m := range regexp.MustCompile(`\('([^']+)',\s*\d+\)`).FindAllStringSubmatch(bloco, -1) {
		seed[m[1]] = true
	}
	require.NotEmpty(t, seed)
	for _, f := range fasesRacao {
		assert.True(t, seed[f.nome], "fase %q nao existe em tipos_racao", f.nome)
	}
	for in, want := range map[string]string{"pre-inicial": "Pre-Inicial", "Terminação": "Finalizacao", "abate": "Finalizacao", "retirada": "Finalizacao", "FINAL": "Finalizacao"} {
		got, ok := faseRacao(in)
		assert.True(t, ok, in)
		assert.Equal(t, want, got, in)
	}
}

func TestInterpretarLeitura_RecebimentoRacao(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocRacaoSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocRecebimento, l.Tipo)
	assert.True(t, l.TipoConfira, "certeza baixa")
	require.Len(t, l.Recebimentos, 1)
	r := l.Recebimentos[0]
	assert.Equal(t, 5000.0, r.QuantidadeKg)
	assert.Equal(t, "Inicial", r.TipoRacaoNome)
	assert.Equal(t, "Racoes Boa Safra", r.Fornecedor)
	assert.Equal(t, "4521", r.NumeroNota)
	assert.Equal(t, []string{"lote_racao"}, r.Confira)

	txt := `{"tipo":"nota fiscal","certeza_tipo":"alta","recebimentos":[{"data":"01/12/2026","quantidade_kg":"12.000 kg","tipo_racao":"engorda"}]}`
	l, err = InterpretarLeituraIA(txt, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocRecebimento, l.Tipo)
	assert.Equal(t, 12000.0, l.Recebimentos[0].QuantidadeKg, "milhar pt-BR")
	assert.Equal(t, "", l.Recebimentos[0].TipoRacaoNome)
	assert.Equal(t, []string{"tipo_racao_nome"}, l.Recebimentos[0].Confira)

	// 5.000 lido como numero JSON (5): pequeno demais para uma nota de racao.
	pouco := `{"tipo":"recebimento_racao","certeza_tipo":"alta","recebimentos":[{"data":"hoje","quantidade_kg":5.000,"tipo_racao":"crescimento"}]}`
	l, err = InterpretarLeituraIA(pouco, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, "Crescimento", l.Recebimentos[0].TipoRacaoNome)
	assert.Equal(t, []string{"quantidade_kg"}, l.Recebimentos[0].Confira)
}

func TestInterpretarLeitura_TipoEIlegivel(t *testing.T) {
	// Tipo desconhecido, mas so um bloco tem dados: e ele, com conferencia.
	l, err := InterpretarLeituraIA(`{"tipo":"desconhecido","certeza_tipo":"alta","mortalidades":[{"data":"hoje","quantidade":5}]}`, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMortalidade, l.Tipo)
	assert.True(t, l.TipoConfira)

	l, err = InterpretarLeituraIA(mock.DocIlegivelSimulado, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocDesconhecido, l.Tipo)
	assert.False(t, l.Legivel)
	assert.NotNil(t, l.Mortalidades)
	assert.NotNil(t, l.Pesagem.PesosG, "blocos vazios, nunca null, para trocar o tipo na tela")

	_, err = InterpretarLeituraIA("Não consegui ler a imagem.", refTeste, causasFoto)
	assert.Error(t, err)
	_, err = InterpretarLeituraIA(`{"tipo": [}`, refTeste, causasFoto)
	assert.Error(t, err)
}

func TestTipoImagemDocumento(t *testing.T) {
	png := append([]byte("\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"), make([]byte, 20)...)
	m, err := tipoImagemDocumento(png)
	require.NoError(t, err)
	assert.Equal(t, "image/png", m)
	_, err = tipoImagemDocumento([]byte("isto nao e imagem"))
	assert.Error(t, err)
	_, err = tipoImagemDocumento([]byte("ID3\x03\x00\x00\x00\x00\x00\x00 audio"))
	assert.Error(t, err, "audio nao passa como foto")
	_, err = tipoImagemDocumento(nil)
	assert.Error(t, err)
	_, err = tipoImagemDocumento([]byte("RIFF\x24\x00\x00\x00WEBPVP8 \x18\x00\x00\x00"))
	assert.Error(t, err, "WebP nao e aceito (sem decodificador na biblioteca padrao)")
}

func imagemCinza(w, h int) *image.Gray {
	img := image.NewGray(image.Rect(0, 0, w, h))
	for i := range img.Pix {
		img.Pix[i] = uint8(i * 7)
	}
	return img
}

// chunkPNG monta um chunk PNG com CRC valido.
func chunkPNG(tipo string, dados []byte) []byte {
	var b bytes.Buffer
	_ = binary.Write(&b, binary.BigEndian, uint32(len(dados)))
	b.WriteString(tipo)
	b.Write(dados)
	_ = binary.Write(&b, binary.BigEndian, crc32.ChecksumIEEE(append([]byte(tipo), dados...)))
	return b.Bytes()
}

func TestSanitizarImagem_TiraMetadados(t *testing.T) {
	const segredo = "GPS-SEGREDO-27.1S-52.6W"

	// JPEG com um segmento APP1 (Exif) logo depois do SOI.
	var j bytes.Buffer
	require.NoError(t, jpeg.Encode(&j, imagemCinza(40, 30), nil))
	exif := append([]byte("Exif\x00\x00"), []byte(segredo)...)
	app1 := append([]byte{0xFF, 0xE1, byte((len(exif) + 2) >> 8), byte(len(exif) + 2)}, exif...)
	comExif := append(append([]byte{}, j.Bytes()[:2]...), append(app1, j.Bytes()[2:]...)...)
	require.Contains(t, string(comExif), segredo)
	limpa, mime, err := SanitizarImagemDocumento(comExif)
	require.NoError(t, err)
	assert.Equal(t, "image/jpeg", mime)
	assert.NotContains(t, string(limpa), segredo)
	assert.NotContains(t, string(limpa), "Exif")
	cfg, err := jpeg.DecodeConfig(bytes.NewReader(limpa))
	require.NoError(t, err)
	assert.Equal(t, 40, cfg.Width)

	// PNG com um chunk tEXt antes do IEND.
	var p bytes.Buffer
	require.NoError(t, png.Encode(&p, imagemCinza(12, 9)))
	iend := bytes.LastIndex(p.Bytes(), []byte("IEND")) - 4
	comTexto := append(append(append([]byte{}, p.Bytes()[:iend]...), chunkPNG("tEXt", []byte("Comment\x00"+segredo))...), p.Bytes()[iend:]...)
	_, err = png.Decode(bytes.NewReader(comTexto))
	require.NoError(t, err, "o PNG de teste e valido")
	limpa, mime, err = SanitizarImagemDocumento(comTexto)
	require.NoError(t, err)
	assert.Equal(t, "image/png", mime)
	assert.NotContains(t, string(limpa), segredo)
	pc, err := png.DecodeConfig(bytes.NewReader(limpa))
	require.NoError(t, err)
	assert.Equal(t, 12, pc.Width, "a largura se mantem")
}

func TestSanitizarImagem_Limites(t *testing.T) {
	var p bytes.Buffer
	require.NoError(t, png.Encode(&p, imagemCinza(maxLadoImagemDocumento+1, 1)))
	_, _, err := SanitizarImagemDocumento(p.Bytes())
	assert.ErrorIs(t, err, errImagemGrandeDemais)

	p.Reset()
	require.NoError(t, png.Encode(&p, imagemCinza(1, maxLadoImagemDocumento+1)))
	_, _, err = SanitizarImagemDocumento(p.Bytes())
	assert.ErrorIs(t, err, errImagemGrandeDemais)

	_, _, err = SanitizarImagemDocumento(append([]byte("\x89PNG\r\n\x1a\n"), make([]byte, 40)...))
	assert.Error(t, err, "PNG corrompido")
}

// D144: leitura pedida por um formulario fica restrita ao tipo esperado.
func TestInterpretarLeitura_TipoEsperado(t *testing.T) {
	ref := refTeste
	ref.TipoEsperado = DocMortalidade
	// O papel certo: segue igual, com o tipo ecoado.
	l, err := InterpretarLeituraIA(mock.DocMortalidadeSimulada, ref, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMortalidade, l.Tipo)
	assert.Equal(t, DocMortalidade, l.TipoEsperado)
	assert.True(t, l.Legivel)
	assert.False(t, l.TipoDiferente)
	assert.Len(t, l.Mortalidades, 2)

	// A IA disse pesagem, mas ha linhas de mortalidade: fica mortalidade, a conferir.
	l, err = InterpretarLeituraIA(`{"tipo":"pesagem","certeza_tipo":"alta","pesagem":{"pesos":[2400]},"mortalidades":[{"data":"hoje","quantidade":4}]}`, ref, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMortalidade, l.Tipo)
	assert.True(t, l.TipoConfira)
	assert.True(t, l.Legivel)

	// Papel de outro tipo (nota de racao): nao serve ao formulario.
	l, err = InterpretarLeituraIA(mock.DocRacaoSimulada, ref, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMortalidade, l.Tipo)
	assert.False(t, l.Legivel)
	assert.True(t, l.TipoDiferente)
	assert.Empty(t, l.Mortalidades)

	// Ilegivel: nao e "outro tipo".
	l, err = InterpretarLeituraIA(mock.DocIlegivelSimulado, ref, causasFoto)
	require.NoError(t, err)
	assert.False(t, l.Legivel)
	assert.False(t, l.TipoDiferente)

	// Sem tipo esperado: o comportamento de antes.
	l, err = InterpretarLeituraIA(mock.DocRacaoSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocRecebimento, l.Tipo)
	assert.True(t, l.Legivel)
	assert.Empty(t, l.TipoEsperado)
}

// D144: a folha de pesagem em caixa traz todas as caixas, com tara e aves.
func TestInterpretarLeitura_PesagemEmCaixas(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocPesagemLoteSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocPesagem, l.Tipo)
	assert.True(t, l.Legivel)
	assert.Equal(t, 1200.0, l.Pesagem.TaraG)
	assert.Equal(t, 10, l.Pesagem.AvesPorGrupo)
	require.Len(t, l.Pesagem.Grupos, 12, "todas as caixas, nao so a media")
	assert.Equal(t, GrupoLido{Quantidade: 10, PesoTotalG: 25400, PesoMedioG: 2420}, l.Pesagem.Grupos[0])
	assert.True(t, l.Pesagem.Grupos[6].Confira)
	assert.False(t, l.Pesagem.Grupos[5].Confira)

	// Sem aves por caixa nem tara: o peso da caixa vem assim mesmo (sem media);
	// "24,5" numa folha sem unidade e kg (a conferir).
	l, err = InterpretarLeituraIA(`{"tipo":"pesagem","certeza_tipo":"alta","pesagem":{"grupos":[{"peso_total":24500},{"peso_total":"24,5"},{"quantidade":10,"peso_total":24000}]}}`, refTeste, causasFoto)
	require.NoError(t, err)
	require.Len(t, l.Pesagem.Grupos, 3)
	assert.Equal(t, GrupoLido{PesoTotalG: 24500}, l.Pesagem.Grupos[0])
	assert.Equal(t, GrupoLido{PesoTotalG: 24500, Confira: true}, l.Pesagem.Grupos[1])
	assert.Equal(t, GrupoLido{Quantidade: 10, PesoTotalG: 24000, PesoMedioG: 2400}, l.Pesagem.Grupos[2])
	assert.Zero(t, l.Pesagem.TaraG)

	// Peso menor que a tara: a conferir, sem media.
	l, err = InterpretarLeituraIA(`{"tipo":"pesagem","pesagem":{"tara":1200,"grupos":[{"quantidade":10,"peso_total":900}]}}`, refTeste, causasFoto)
	require.NoError(t, err)
	require.Len(t, l.Pesagem.Grupos, 1)
	assert.True(t, l.Pesagem.Grupos[0].Confira)
	assert.Zero(t, l.Pesagem.Grupos[0].PesoMedioG)
}
