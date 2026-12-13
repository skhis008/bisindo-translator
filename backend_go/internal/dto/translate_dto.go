package dto

type GlossToTexRequest struct {
	Glosses []string `json:"gloses" binding:"required.min=1"`
	Expression string `json:"expression"`
}


