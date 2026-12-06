package mapa

import "strings"

// comFonte troca a atribuicao da Open-Meteo pela do provedor ativo (no fixture,
// "dados simulados"), para a tela nunca atribuir dado simulado a Open-Meteo.
func comFonte(man Manifest, fonte string) Manifest {
	if fonte == "" || fonte == AtribuicaoOM {
		return man
	}
	man.Atribuicao = strings.ReplaceAll(man.Atribuicao, AtribuicaoOM, fonte)
	cams := make([]Camada, len(man.Camadas))
	copy(cams, man.Camadas)
	for i := range cams {
		if cams[i].Atribuicao == AtribuicaoOM {
			cams[i].Atribuicao = fonte
		}
	}
	man.Camadas = cams
	return man
}
