package service

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/storage"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Limites de midia (INT-018, IA-001).
const (
	MaxPhotoSize = 8 << 20 // 8 MB
	MaxAudioSize = 8 << 20 // 8 MB

	// MidiaURLTTL e a validade das URLs pre-assinadas de leitura.
	MidiaURLTTL = 15 * time.Minute
	// MidiaUploadTTL e a validade da URL pre-assinada de envio direto.
	MidiaUploadTTL = 15 * time.Minute
)

// Contextos de midia (a quem a midia pertence dentro do lote).
const (
	ContextoChat        = "chat"
	ContextoMortalidade = "mortalidade"
	ContextoChecklist   = "checklist"
	ContextoIACampo     = "ia_campo"
	// ContextoDocumento: foto de anotacao ou ficha de papel lida pela IA
	// (D101). Nasce pendente e so fica como evidencia se o usuario confirmar.
	ContextoDocumento = "documento"
	// ContextoVisita: fotos da visita tecnica e dos itens avaliados (D127).
	ContextoVisita = "visita"
	// ContextoFechamento: foto do papel da ficha assinado (comprovante, D133).
	ContextoFechamento = "fechamento"
	// Midias fora de lote (000301): foto e biosseguridade da granja, foto de perfil.
	ContextoGranja        = "granja"
	ContextoBiosseguranca = "biosseguranca"
	ContextoPerfil        = "perfil"
)

// ContextoValido informa se o contexto e conhecido.
func ContextoValido(c string) bool {
	switch c {
	case ContextoChat, ContextoMortalidade, ContextoChecklist, ContextoIACampo, ContextoDocumento, ContextoVisita, ContextoFechamento,
		ContextoGranja, ContextoBiosseguranca, ContextoPerfil:
		return true
	}
	return false
}

// ContextoDeGranja informa se a midia pertence a uma granja.
func ContextoDeGranja(c string) bool { return c == ContextoGranja || c == ContextoBiosseguranca }

// AlvoMidia e o dono da midia: um lote, uma granja ou (ambos nil) o proprio
// usuario que envia (foto de perfil).
type AlvoMidia struct {
	LoteID   *uuid.UUID
	GranjaID *uuid.UUID
}

func (a AlvoMidia) prefixo(usuarioID uuid.UUID) string {
	switch {
	case a.LoteID != nil:
		return "lotes/" + a.LoteID.String()
	case a.GranjaID != nil:
		return "granjas/" + a.GranjaID.String()
	}
	return "usuarios/" + usuarioID.String()
}

// Erros de midia.
var (
	ErrMidiaTipo       = errors.New("tipo de arquivo nao permitido (aceitos: JPEG, PNG, WebP, MP3, OGG, M4A, WebM, WAV)")
	ErrMidiaTamanho    = errors.New("arquivo maior que o permitido")
	ErrMidiaVazia      = errors.New("arquivo vazio")
	ErrMidiaNaoExiste  = errors.New("midia nao encontrada")
	ErrMidiaPendente   = errors.New("midia ainda nao confirmada")
	ErrMidiaNaoEnviada = errors.New("o arquivo ainda nao foi enviado ao storage")
	ErrStorageOff      = errors.New("storage de midia nao configurado")
)

// tiposMidia: MIME canonico -> extensao e categoria.
var tiposMidia = map[string]struct {
	ext   string
	audio bool
}{
	"image/jpeg": {".jpg", false},
	"image/png":  {".png", false},
	"image/webp": {".webp", false},
	"audio/mpeg": {".mp3", true},
	"audio/ogg":  {".ogg", true},
	"audio/mp4":  {".m4a", true},
	"audio/webm": {".webm", true},
	"audio/wav":  {".wav", true},
}

// DetectarTipoMidia decide o MIME pelo conteudo (nunca so pelo que o cliente
// declara, INT-018). declarado so desempata conteineres de audio/video
// (MP4/WebM sao detectados como video).
func DetectarTipoMidia(head []byte, declarado string) (string, error) {
	det := http.DetectContentType(head)
	if i := strings.IndexByte(det, ';'); i >= 0 {
		det = det[:i]
	}
	decl := strings.ToLower(strings.TrimSpace(declarado))
	if i := strings.IndexByte(decl, ';'); i >= 0 {
		decl = decl[:i]
	}
	switch det {
	case "image/jpeg", "image/png", "image/webp", "audio/mpeg":
		return det, nil
	case "application/ogg", "audio/ogg":
		return "audio/ogg", nil
	case "audio/wave":
		return "audio/wav", nil
	case "video/mp4":
		if strings.HasPrefix(decl, "audio/") || decl == "" {
			return "audio/mp4", nil
		}
	case "video/webm":
		if strings.HasPrefix(decl, "audio/") || decl == "" {
			return "audio/webm", nil
		}
	}
	// Conteiner ISO-BMFF (ftyp) que o sniffer nao reconhece, declarado como audio.
	if len(head) >= 12 && string(head[4:8]) == "ftyp" && strings.HasPrefix(decl, "audio/") {
		return "audio/mp4", nil
	}
	// MP3 sem cabecalho ID3: frame sync 0xFFEx.
	if len(head) >= 2 && head[0] == 0xFF && head[1]&0xE0 == 0xE0 && strings.HasPrefix(decl, "audio/") {
		return "audio/mpeg", nil
	}
	return "", ErrMidiaTipo
}

func limiteDe(mime string) int64 {
	if tiposMidia[mime].audio {
		return MaxAudioSize
	}
	return MaxPhotoSize
}

// MidiaService grava e entrega midias pelo storage S3 (INT-001). A
// autorizacao por lote e feita pelo handler com internal/authz (SEC-016).
type MidiaService struct {
	db     *gorm.DB
	store  storage.ObjectStorage
	logger *slog.Logger
	now    func() time.Time
}

// NewMidiaService cria o servico. store nil = storage desligado (501).
func NewMidiaService(db *gorm.DB, store storage.ObjectStorage, logger *slog.Logger) *MidiaService {
	return &MidiaService{db: db, store: store, logger: logger, now: time.Now}
}

// Habilitado informa se ha storage configurado.
func (s *MidiaService) Habilitado() bool { return s != nil && s.store != nil }

func objectKey(prefixo, contexto string, id uuid.UUID, ext string) string {
	return fmt.Sprintf("%s/%s/%s%s", prefixo, contexto, id, ext)
}

// Enviar grava o arquivo recebido pelo backend (multipart, inclusive bytes da web).
func (s *MidiaService) Enviar(ctx context.Context, usuarioID uuid.UUID, alvo AlvoMidia, contexto, declarado string, r io.Reader, size int64) (*model.Midia, error) {
	if !s.Habilitado() {
		return nil, ErrStorageOff
	}
	if size == 0 {
		return nil, ErrMidiaVazia
	}
	head := make([]byte, 512)
	n, err := io.ReadFull(r, head)
	if err != nil && !errors.Is(err, io.ErrUnexpectedEOF) && !errors.Is(err, io.EOF) {
		return nil, err
	}
	head = head[:n]
	if n == 0 {
		return nil, ErrMidiaVazia
	}
	mime, err := DetectarTipoMidia(head, declarado)
	if err != nil {
		return nil, err
	}
	if size > limiteDe(mime) {
		return nil, ErrMidiaTamanho
	}
	id := uuid.New()
	m := &model.Midia{
		ID: id, UsuarioID: usuarioID, LoteID: alvo.LoteID, GranjaID: alvo.GranjaID, Contexto: contexto,
		ObjectKey:   objectKey(alvo.prefixo(usuarioID), contexto, id, tiposMidia[mime].ext),
		ContentType: mime, Tamanho: size, Status: "ativo", CreatedAt: s.now().UTC(),
	}
	now := m.CreatedAt
	m.ConfirmadoEm = &now
	body := io.MultiReader(bytes.NewReader(head), io.LimitReader(r, size-int64(n)))
	if err := s.store.Put(ctx, m.ObjectKey, body, size, mime); err != nil {
		return nil, fmt.Errorf("gravar no storage: %w", err)
	}
	if err := s.db.WithContext(ctx).Create(m).Error; err != nil {
		_ = s.store.Delete(context.Background(), m.ObjectKey)
		return nil, err
	}
	return m, nil
}

// GuardarPendente grava no storage bytes ja lidos pelo backend como midia
// PENDENTE (D101: foto de anotacao). Ela so vira evidencia quando o usuario
// confirma (POST /midias/:id/confirmar); se nao confirmar, o job
// midias-pendentes apaga depois do prazo. O tipo vem do conteudo.
func (s *MidiaService) GuardarPendente(ctx context.Context, usuarioID uuid.UUID, alvo AlvoMidia, contexto string, dados []byte) (*model.Midia, error) {
	if !s.Habilitado() {
		return nil, ErrStorageOff
	}
	if len(dados) == 0 {
		return nil, ErrMidiaVazia
	}
	head := dados
	if len(head) > 512 {
		head = head[:512]
	}
	mime, err := DetectarTipoMidia(head, "")
	if err != nil {
		return nil, err
	}
	if int64(len(dados)) > limiteDe(mime) {
		return nil, ErrMidiaTamanho
	}
	id := uuid.New()
	m := &model.Midia{
		ID: id, UsuarioID: usuarioID, LoteID: alvo.LoteID, GranjaID: alvo.GranjaID, Contexto: contexto,
		ObjectKey:   objectKey(alvo.prefixo(usuarioID), contexto, id, tiposMidia[mime].ext),
		ContentType: mime, Tamanho: int64(len(dados)), Status: "pendente", CreatedAt: s.now().UTC(),
	}
	if err := s.store.Put(ctx, m.ObjectKey, bytes.NewReader(dados), int64(len(dados)), mime); err != nil {
		return nil, fmt.Errorf("gravar no storage: %w", err)
	}
	if err := s.db.WithContext(ctx).Create(m).Error; err != nil {
		_ = s.store.Delete(context.Background(), m.ObjectKey)
		return nil, err
	}
	return m, nil
}

// UploadPreparado e a resposta do envio direto ao storage.
type UploadPreparado struct {
	Midia     *model.Midia
	UploadURL string
	ExpiraEm  time.Time
}

// PrepararUpload cria a midia pendente e a URL PUT pre-assinada. O app envia
// direto ao storage e chama Confirmar, que valida tamanho e conteudo.
func (s *MidiaService) PrepararUpload(ctx context.Context, usuarioID uuid.UUID, alvo AlvoMidia, contexto, declarado string, tamanho int64) (*UploadPreparado, error) {
	if !s.Habilitado() {
		return nil, ErrStorageOff
	}
	decl := strings.ToLower(strings.TrimSpace(declarado))
	info, ok := tiposMidia[decl]
	if !ok {
		return nil, ErrMidiaTipo
	}
	if tamanho <= 0 {
		return nil, ErrMidiaVazia
	}
	if tamanho > limiteDe(decl) {
		return nil, ErrMidiaTamanho
	}
	id := uuid.New()
	m := &model.Midia{
		ID: id, UsuarioID: usuarioID, LoteID: alvo.LoteID, GranjaID: alvo.GranjaID, Contexto: contexto,
		ObjectKey:   objectKey(alvo.prefixo(usuarioID), contexto, id, info.ext),
		ContentType: decl, Tamanho: tamanho, Status: "pendente", CreatedAt: s.now().UTC(),
	}
	u, err := s.store.PresignPut(ctx, m.ObjectKey, MidiaUploadTTL)
	if err != nil {
		return nil, err
	}
	if err := s.db.WithContext(ctx).Create(m).Error; err != nil {
		return nil, err
	}
	return &UploadPreparado{Midia: m, UploadURL: u, ExpiraEm: s.now().Add(MidiaUploadTTL)}, nil
}

// Confirmar valida o objeto enviado direto ao storage e ativa a midia.
// Arquivo ausente, grande demais ou de tipo invalido e apagado.
func (s *MidiaService) Confirmar(ctx context.Context, usuarioID, midiaID uuid.UUID) (*model.Midia, error) {
	if !s.Habilitado() {
		return nil, ErrStorageOff
	}
	var m model.Midia
	res := s.db.WithContext(ctx).Where("id = ? AND usuario_id = ?", midiaID, usuarioID).Limit(1).Find(&m)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, ErrMidiaNaoExiste
	}
	if m.Status == "ativo" {
		return &m, nil
	}
	info, err := s.store.Head(ctx, m.ObjectKey)
	if errors.Is(err, storage.ErrNotFound) {
		return nil, ErrMidiaNaoEnviada
	}
	if err != nil {
		return nil, err
	}
	rejeitar := func(e error) (*model.Midia, error) {
		_ = s.store.Delete(ctx, m.ObjectKey)
		s.db.WithContext(ctx).Delete(&model.Midia{}, "id = ?", m.ID)
		return nil, e
	}
	if info.Size == 0 {
		return rejeitar(ErrMidiaVazia)
	}
	head, err := s.store.ReadPrefix(ctx, m.ObjectKey, 512)
	if err != nil {
		return nil, err
	}
	mime, err := DetectarTipoMidia(head, m.ContentType)
	if err != nil || tiposMidia[mime].audio != tiposMidia[m.ContentType].audio {
		return rejeitar(ErrMidiaTipo)
	}
	if info.Size > limiteDe(mime) {
		return rejeitar(ErrMidiaTamanho)
	}
	now := s.now().UTC()
	if err := s.db.WithContext(ctx).Model(&m).Updates(map[string]interface{}{
		"status": "ativo", "content_type": mime, "tamanho": info.Size, "confirmado_em": now,
	}).Error; err != nil {
		return nil, err
	}
	m.Status, m.ContentType, m.Tamanho, m.ConfirmadoEm = "ativo", mime, info.Size, &now
	return &m, nil
}

// Buscar devolve a midia (sem autorizacao; o handler autoriza pelo lote).
func (s *MidiaService) Buscar(ctx context.Context, id uuid.UUID) (*model.Midia, error) {
	var m model.Midia
	res := s.db.WithContext(ctx).Where("id = ?", id).Limit(1).Find(&m)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, ErrMidiaNaoExiste
	}
	return &m, nil
}

// URL gera a URL pre-assinada de leitura de uma midia ativa.
func (s *MidiaService) URL(ctx context.Context, m *model.Midia) (string, time.Time, error) {
	if !s.Habilitado() {
		return "", time.Time{}, ErrStorageOff
	}
	if m.Status != "ativo" {
		return "", time.Time{}, ErrMidiaPendente
	}
	u, err := s.store.PresignGet(ctx, m.ObjectKey, MidiaURLTTL)
	return u, s.now().Add(MidiaURLTTL), err
}

// URLPorID gera a URL de uma midia pelo ID ("" se indisponivel).
func (s *MidiaService) URLPorID(ctx context.Context, id uuid.UUID) string {
	if !s.Habilitado() {
		return ""
	}
	m, err := s.Buscar(ctx, id)
	if err != nil {
		return ""
	}
	u, _, err := s.URL(ctx, m)
	if err != nil {
		return ""
	}
	return u
}

// LimparPendentes apaga uploads diretos nunca confirmados (job do scheduler).
func (s *MidiaService) LimparPendentes(ctx context.Context, idade time.Duration) (int, error) {
	if !s.Habilitado() {
		return 0, nil
	}
	var ms []model.Midia
	if err := s.db.WithContext(ctx).Where("status = 'pendente' AND created_at < ?", s.now().Add(-idade)).
		Limit(500).Find(&ms).Error; err != nil {
		return 0, err
	}
	for _, m := range ms {
		_ = s.store.Delete(ctx, m.ObjectKey)
		s.db.WithContext(ctx).Delete(&model.Midia{}, "id = ?", m.ID)
	}
	return len(ms), nil
}

// Remover implementa privacidade.MidiaRemover: apaga do storage os objetos
// referenciados por chave ("lotes/...") ou por URL do proprio storage
// (pre-assinada ou nao). Referencias externas sao ignoradas.
func (s *MidiaService) Remover(ctx context.Context, refs []string) error {
	if !s.Habilitado() {
		return nil
	}
	var errs []error
	for _, ref := range refs {
		key := ChaveDaReferencia(ref)
		if key == "" {
			continue
		}
		if err := s.store.Delete(ctx, key); err != nil {
			errs = append(errs, err)
		}
	}
	return errors.Join(errs...)
}

// ChaveDaReferencia extrai a chave ("lotes/...", "granjas/..." ou
// "usuarios/...") de uma chave ou URL ("" se externa).
func ChaveDaReferencia(ref string) string {
	ref = strings.TrimSpace(ref)
	if i := strings.IndexByte(ref, '?'); i >= 0 {
		ref = ref[:i]
	}
	i := -1
	for _, p := range []string{"lotes/", "granjas/", "usuarios/"} {
		if j := strings.Index(ref, p); j >= 0 && (i < 0 || j < i) {
			i = j
		}
	}
	if i < 0 {
		return ""
	}
	k := ref[i:]
	if strings.Contains(k, "..") {
		return ""
	}
	return k
}

// ExpurgarAntigas apaga do storage e do banco as midias dos contextos mais
// antigas que o corte (retencao D63). Ate 1000 por chamada; se o storage
// falhar, as linhas restantes ficam para a proxima execucao.
func (s *MidiaService) ExpurgarAntigas(ctx context.Context, contextos []string, corte time.Time) (int64, error) {
	var ms []model.Midia
	if err := s.db.WithContext(ctx).Where("contexto IN ? AND created_at < ?", contextos, corte).
		Order("created_at").Limit(1000).Find(&ms).Error; err != nil {
		return 0, err
	}
	var n int64
	for _, m := range ms {
		if s.Habilitado() {
			if err := s.store.Delete(ctx, m.ObjectKey); err != nil {
				return n, err
			}
		}
		if err := s.db.WithContext(ctx).Delete(&model.Midia{}, "id = ?", m.ID).Error; err != nil {
			return n, err
		}
		n++
	}
	return n, nil
}

// ExpurgarDoTitular apaga do storage e do banco, na exclusao de conta (D61),
// as midias enviadas pelo titular e as do chat dos lotes dele.
func (s *MidiaService) ExpurgarDoTitular(ctx context.Context, usuarioID uuid.UUID) (int64, error) {
	var ms []model.Midia
	if err := s.db.WithContext(ctx).Where(`usuario_id = ? OR (contexto = 'chat' AND lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?))
		OR granja_id IN (SELECT id FROM granjas WHERE usuario_id = ?)`, usuarioID, usuarioID, usuarioID).Find(&ms).Error; err != nil {
		return 0, err
	}
	var n int64
	for _, m := range ms {
		if s.Habilitado() {
			if err := s.store.Delete(ctx, m.ObjectKey); err != nil {
				return n, err
			}
		}
		if err := s.db.WithContext(ctx).Delete(&model.Midia{}, "id = ?", m.ID).Error; err != nil {
			return n, err
		}
		n++
	}
	return n, nil
}

// ErrMidiaReferencia: midia citada por um registro nao existe, nao esta
// ativa ou pertence a outro dono/contexto.
var ErrMidiaReferencia = errors.New("midia invalida para este registro")

// ValidarMidias confere que cada id e uma midia ativa do contexto e do alvo
// informados (lote ou granja; perfil = do proprio usuario). Quem guarda a foto
// guarda o midia_id, nunca a URL pre-assinada (que expira).
func ValidarMidias(ctx context.Context, db *gorm.DB, ids []uuid.UUID, alvo AlvoMidia, usuarioID uuid.UUID, contexto string) error {
	if len(ids) == 0 {
		return nil
	}
	uniq := map[uuid.UUID]bool{}
	for _, id := range ids {
		uniq[id] = true
	}
	q := db.WithContext(ctx).Model(&model.Midia{}).Where("id IN ? AND contexto = ? AND status = 'ativo'", ids, contexto)
	switch {
	case alvo.LoteID != nil:
		q = q.Where("lote_id = ?", *alvo.LoteID)
	case alvo.GranjaID != nil:
		q = q.Where("granja_id = ?", *alvo.GranjaID)
	default:
		q = q.Where("usuario_id = ? AND lote_id IS NULL AND granja_id IS NULL", usuarioID)
	}
	var n int64
	if err := q.Count(&n).Error; err != nil {
		return err
	}
	if int(n) != len(uniq) {
		return ErrMidiaReferencia
	}
	return nil
}

// Validar e ValidarMidias com o banco do servico.
func (s *MidiaService) Validar(ctx context.Context, ids []uuid.UUID, alvo AlvoMidia, usuarioID uuid.UUID, contexto string) error {
	return ValidarMidias(ctx, s.db, ids, alvo, usuarioID, contexto)
}
