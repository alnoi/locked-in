package planning

import (
	api "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/google/uuid"
	"testing"
	"time"
)

func TestExpandBlocksIncludesExceptionsAndMidnight(t *testing.T) {
	start := time.Date(2026, 12, 7, 23, 0, 0, 0, time.UTC)
	moved := time.Date(2026, 12, 8, 2, 0, 0, 0, time.UTC)
	tests := []struct {
		name       string
		weekdays   []int
		exceptions []api.CalendarBlockException
		wantStart  time.Time
	}{
		{name: "overnight_one_off", wantStart: start},
		{name: "overnight_weekly", weekdays: []int{1}, wantStart: start},
		{name: "moved_occurrence", weekdays: []int{1}, exceptions: []api.CalendarBlockException{{OccurrenceDate: "2026-12-07", StartsAt: moved, DurationMinutes: 60}}, wantStart: moved},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			blocks, err := ExpandBlocks([]api.CalendarBlockOut{{ID: uuid.New(), Title: "Sleep", StartsAt: start, DurationMinutes: 480, TimeZone: "UTC", Weekdays: tt.weekdays, Exceptions: tt.exceptions}}, time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC), time.Date(2026, 12, 9, 0, 0, 0, 0, time.UTC))
			if err != nil {
				t.Fatal(err)
			}
			if len(blocks) != 1 || !blocks[0].StartsAt.Equal(tt.wantStart) {
				t.Fatalf("blocks=%v", blocks)
			}
		})
	}
}
func TestBoundsUsesLocalDatesAcrossDST(t *testing.T) {
	from, to, err := Bounds(Range{From: "2026-03-29", To: "2026-03-30"}, "Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	if to.Sub(from) != 23*time.Hour {
		t.Fatal("lost local calendar day at DST change")
	}
}
