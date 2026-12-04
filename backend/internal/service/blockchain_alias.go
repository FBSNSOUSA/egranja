package service

import "github.com/FBSNSOUSA/egranja/backend/internal/trilha"

// BlockchainService e o nome antigo da trilha de auditoria (D17). O tipo vive
// em internal/trilha; o alias evita mexer nos handlers de outros pacotes, que
// so chamam RegistrarEvento(loteID, evento, dados).
type BlockchainService = trilha.Service
