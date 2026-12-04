package operacional

import "fmt"

// Fixtures de NF-e usadas pelos testes do pacote e do servidor (nao ha
// dependencia de testing: panic em caso impossivel).

// ChaveComDV completa os 43 primeiros digitos com o DV aceito por ValidarChaveNFe.
func ChaveComDV(prefixo43 string) string {
	for d := 0; d < 10; d++ {
		c := fmt.Sprintf("%s%d", prefixo43, d)
		if ValidarChaveNFe(c) == nil {
			return c
		}
	}
	panic("prefixo de chave sem DV valido: " + prefixo43)
}

// XMLNFeTeste monta uma NF-e 4.00 de racao (com ou sem o envelope nfeProc).
func XMLNFeTeste(chave string, envelope bool) string {
	nfe := fmt.Sprintf(`<NFe xmlns="http://www.portalfiscal.inf.br/nfe"><infNFe Id="NFe%s" versao="4.00">
<ide><nNF>1234</nNF><serie>1</serie><dhEmi>2026-11-20T10:30:00-03:00</dhEmi></ide>
<emit><CNPJ>12345678000195</CNPJ><xNome>Racoes Boa Safra Ltda</xNome></emit>
<det nItem="1"><prod><cProd>R1</cProd><xProd>Racao inicial</xProd><uCom>KG</uCom><qCom>5000.0000</qCom><vUnCom>2.1000</vUnCom><vProd>10500.00</vProd></prod></det>
<det nItem="2"><prod><cProd>R2</cProd><xProd>Premix</xProd><uCom>TON</uCom><qCom>1.5000</qCom><vUnCom>1000.0000</vUnCom><vProd>1500.00</vProd></prod></det>
<det nItem="3"><prod><cProd>S1</cProd><xProd>Saco</xProd><uCom>UN</uCom><qCom>10</qCom><vUnCom>1.00</vUnCom><vProd>10.00</vProd></prod></det>
<total><ICMSTot><vNF>12010.00</vNF></ICMSTot></total>
<transp><vol><pesoL>6500.000</pesoL><pesoB>6600.000</pesoB></vol></transp>
</infNFe></NFe>`, chave)
	if envelope {
		return `<?xml version="1.0" encoding="UTF-8"?><nfeProc versao="4.00" xmlns="http://www.portalfiscal.inf.br/nfe">` + nfe + `<protNFe/></nfeProc>`
	}
	return nfe
}
