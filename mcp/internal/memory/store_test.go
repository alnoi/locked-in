package memory

import (
	"errors"
	"os"
	"testing"
)

func TestPrivateMemoryIsolationAndOptimisticWrites(t *testing.T) {
	directory := t.TempDir()
	first := &Store{Directory: directory}
	second := &Store{Directory: directory}
	profile := Profile{Preferences: "Evening work", Estimates: []Estimate{{Kind: "Small AI-assisted bug fix", Minutes: 45, Samples: 2, Evidence: "User confirmed actual active work"}}}
	saved, err := first.Update("https://api.trackit.day", "first", profile, 0)
	if err != nil {
		t.Fatal(err)
	}
	if saved.Revision != 1 {
		t.Fatal("missing version")
	}
	if _, err := second.Update("https://api.trackit.day", "first", Profile{}, 0); !errors.Is(err, ErrConflict) {
		t.Fatal("stale update accepted")
	}
	for _, scope := range []struct{ source, user string }{{"https://other.example", "first"}, {"https://api.trackit.day", "second"}} {
		value, err := first.Read(scope.source, scope.user)
		if err != nil || value.Revision != 0 {
			t.Fatal("profile leaked across server/account")
		}
	}
	info, err := os.Stat(first.path("https://api.trackit.day", "first"))
	if err != nil || info.Mode().Perm() != 0600 {
		t.Fatal("private memory permissions")
	}
	if _, err := first.Update("https://api.trackit.day", "first", Profile{Estimates: []Estimate{{Minutes: 50, Samples: 1}}}, 1); !errors.Is(err, ErrInvalid) {
		t.Fatal("unsupported effort claim accepted")
	}
}
