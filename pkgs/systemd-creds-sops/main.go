// SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net"
	"os"
	"os/signal"
	"path/filepath"
	"sync"
	"syscall"
	"time"

	"github.com/coreos/go-systemd/v22/activation"
	"github.com/coreos/go-systemd/v22/daemon"
	"github.com/coreos/go-systemd/v22/journal"
	"github.com/coreos/go-systemd/v22/unit"
	"github.com/getsops/sops/v3/decrypt"
	"github.com/systemd/slog-journal"
)

var dir = flag.String("dir", "", "directory containing secret files")

func main() {
	flag.Parse()

	logger, err := newLogger()
	if err != nil {
		fmt.Fprintf(os.Stderr, "failed to initialize journal logging: %v\n", err)
		os.Exit(1)
	}

	if len(*dir) < 1 {
		logger.Error("must supply -dir flag")
		flag.Usage()
		os.Exit(1)
	}

	if info, err := os.Stat(*dir); err != nil {
		logger.Error("failed to stat secret directory", slog.String("DIR", *dir), slog.Any("ERROR", err))
		os.Exit(1)
	} else if !info.IsDir() {
		logger.Error("secret directory is not a directory", slog.String("DIR", *dir))
		os.Exit(1)
	}

	listeners, err := activation.Listeners()
	if err != nil {
		logger.Error("failed to get socket activation listeners", slog.Any("ERROR", err))
		os.Exit(1)
	}

	if len(listeners) < 1 {
		logger.Error("no listening file descriptors provided")
		os.Exit(1)
	}

	l := listeners[0]
	defer l.Close()

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	if err := renewIdleDeadline(l); err != nil {
		logger.Error("failed to arm idle deadline", slog.Any("ERROR", err))
		os.Exit(1)
	}

	_, _ = daemon.SdNotify(true, daemon.SdNotifyReady)

	if err := serve(l, ctx.Done(), logger); err != nil {
		logger.Error("server failed", slog.Any("ERROR", err))
		os.Exit(1)
	}
}

func newLogger() (*slog.Logger, error) {
	if ok, err := journal.StderrIsJournalStream(); err != nil {
		return nil, err
	} else if ok {
		h, err := slogjournal.NewHandler(nil)
		if err != nil {
			return nil, err
		}
		return slog.New(h), nil
	}

	return slog.New(slog.NewTextHandler(os.Stderr, nil)), nil
}

const idleTimeout = 10 * time.Second

type deadlineSetter interface {
	SetDeadline(time.Time) error
}

type shutdownReason string

const (
	shutdownSignal shutdownReason = "signal"
	shutdownIdle   shutdownReason = "idle"
)

func renewIdleDeadline(l net.Listener) error {
	setter, ok := l.(deadlineSetter)
	if !ok {
		return fmt.Errorf("listener %T does not support deadlines", l)
	}
	if err := setter.SetDeadline(time.Now().Add(idleTimeout)); err != nil {
		return fmt.Errorf("setting accept deadline: %w", err)
	}
	return nil
}

func stoppingClosed(stopping <-chan struct{}) bool {
	select {
	case <-stopping:
		return true
	default:
		return false
	}
}

func serve(l net.Listener, stopping <-chan struct{}, logger *slog.Logger) error {
	var requests sync.WaitGroup

	var reason shutdownReason

	for {
		conn, err := l.Accept()
		if err != nil {
			if stoppingClosed(stopping) {
				reason = shutdownSignal
				break
			}
			if errors.Is(err, os.ErrDeadlineExceeded) {
				reason = shutdownIdle
				break
			}
			return fmt.Errorf("accept: %w", err)
		}

		requests.Add(1)
		go func(c net.Conn) {
			defer requests.Done()
			defer c.Close()

			unixConn := c.(*net.UnixConn)
			localAddr := c.LocalAddr()
			connFile, err := unixConn.File()
			if err != nil {
				logger.Error("failed to get file descriptor for connection",
					slog.String("LOCAL_ADDR", localAddr.String()),
					slog.Any("ERROR", err))
				return
			}
			defer connFile.Close()

			sockaddr, err := syscall.Getpeername(int(connFile.Fd()))
			if err != nil {
				logger.Error("failed to get peer name for connection",
					slog.String("LOCAL_ADDR", localAddr.String()),
					slog.Any("ERROR", err))
				return
			}

			name := sockaddr.(*syscall.SockaddrUnix).Name
			if name[0] != '@' {
				logger.Error("peer name doesn't start with @", slog.String("PEER_NAME", name))
				return
			}

			secretFile := filepath.Join(*dir, unit.UnitNamePathUnescape(filepath.Base(name)))
			cleartext, err := decrypt.File(secretFile, filepath.Ext(name))
			if err != nil {
				logger.Error("failed to decrypt secret",
					slog.String("SECRET_FILE", secretFile),
					slog.Any("ERROR", err))
				return
			}

			_, err = conn.Write(cleartext)
			if err != nil {
				logger.Error("failed to write credential to connection",
					slog.String("LOCAL_ADDR", localAddr.String()),
					slog.String("SECRET_FILE", secretFile),
					slog.Any("ERROR", err))
				return
			}
		}(conn)

		if err := renewIdleDeadline(l); err != nil {
			if stoppingClosed(stopping) {
				reason = shutdownSignal
				break
			}
			requests.Wait()
			return fmt.Errorf("renewing idle deadline: %w", err)
		}
	}

	logger.Info("shutting down", slog.String("REASON", string(reason)))
	requests.Wait()
	return nil
}
