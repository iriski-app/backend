package main

import (
	"testing"
	"time"
)

func TestNextRun(t *testing.T) {
	loc, err := time.LoadLocation("Europe/Moscow")
	if err != nil {
		t.Fatal(err)
	}
	for _, tt := range []struct{ now, want string }{
		{"2026-12-27T01:59:00+03:00", "2026-12-27T02:00:00+03:00"},
		{"2026-12-27T02:00:00+03:00", "2026-12-28T02:00:00+03:00"},
		{"2026-12-31T23:59:00+03:00", "2027-01-01T02:00:00+03:00"},
		{"2026-12-26T23:00:00Z", "2026-12-28T02:00:00+03:00"},
	} {
		now, err := time.Parse(time.RFC3339, tt.now)
		if err != nil {
			t.Fatal(err)
		}
		if got := nextRun(now, loc).Format(time.RFC3339); got != tt.want {
			t.Errorf("nextRun(%s) = %s; want %s", tt.now, got, tt.want)
		}
	}
}
