package main

import (
	"context"
	"errors"
	"log/slog"
	"os"
	"os/exec"
	"os/signal"
	"syscall"
	"time"
	_ "time/tzdata"
)

func nextRun(now time.Time, loc *time.Location) time.Time {
	local := now.In(loc)
	next := time.Date(local.Year(), local.Month(), local.Day(), 2, 0, 0, 0, loc)
	if !next.After(local) {
		next = next.AddDate(0, 0, 1)
	}
	return next
}

func main() {
	slog.SetDefault(slog.New(slog.NewJSONHandler(os.Stdout, nil)))
	loc, err := time.LoadLocation("Europe/Moscow")
	if err != nil {
		slog.Error("load Moscow timezone", "error", err)
		os.Exit(1)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	for {
		next := nextRun(time.Now(), loc)
		slog.Info("waiting for scheduled update", "next_run", next.Format(time.RFC3339))
		timer := time.NewTimer(time.Until(next))
		select {
		case <-ctx.Done():
			timer.Stop()
			return
		case <-timer.C:
		}
		cmd := exec.CommandContext(ctx, "bash", "scripts/update-market-data.sh")
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		if err := cmd.Run(); err != nil && !errors.Is(ctx.Err(), context.Canceled) {
			slog.Error("scheduled update failed", "error", err)
		} else if err == nil {
			slog.Info("scheduled update finished")
		}
		if ctx.Err() != nil {
			return
		}
	}
}
