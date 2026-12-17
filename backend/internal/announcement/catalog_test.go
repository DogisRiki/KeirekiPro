package announcement

import (
	"reflect"
	"testing"
)

// Service の Catalog が、組み立てたときに受け取った一覧の用途、差し込みの項目、絞り込みの条件を、並びを変えずに返すことを
// 確かめる。HTTP の受け口は、この一覧を答えに詰め替える。
func TestService_Catalog(t *testing.T) {
	want := testCatalog()
	got := New(Deps{Catalog: want}).Catalog()

	if !reflect.DeepEqual(got.Purposes, want.Purposes) {
		t.Errorf("用途 = %+v, want %+v", got.Purposes, want.Purposes)
	}
	keys := func(c Catalog) (placeholders, filters []string) {
		for _, p := range c.Placeholders {
			placeholders = append(placeholders, p.Key+"/"+p.Label+"/"+p.Description+"/"+p.Fallback)
		}
		for _, f := range c.Filters {
			filters = append(filters, f.Key+"/"+f.Label+"/"+string(f.ValueType))
		}
		return placeholders, filters
	}
	gotP, gotF := keys(got)
	wantP, wantF := keys(want)
	if !reflect.DeepEqual(gotP, wantP) || !reflect.DeepEqual(gotF, wantF) {
		t.Errorf("差し込みの項目と条件 = %q %q, want %q %q", gotP, gotF, wantP, wantF)
	}
	if got.Placeholders[0].Value == nil || got.Filters[0].Match == nil {
		t.Error("値を作る関数と利用者を絞る関数が渡らない")
	}
}
