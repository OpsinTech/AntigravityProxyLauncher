package handler

import (
	"bytes"
	"errors"
	"io"
	"log"
	"strings"
	"testing"
)

// streamReader yields the given chunks (one per Read), then ends with term.
type streamReader struct {
	chunks [][]byte
	term   error
}

func (s *streamReader) Read(p []byte) (int, error) {
	if len(s.chunks) == 0 {
		return 0, s.term
	}
	n := copy(p, s.chunks[0])
	s.chunks = s.chunks[1:]
	return n, nil
}

func (s *streamReader) Close() error { return nil }

func captureLog(t *testing.T) *bytes.Buffer {
	t.Helper()
	buf := &bytes.Buffer{}
	prevWriter := log.Writer()
	prevFlags := log.Flags()
	log.SetOutput(buf)
	log.SetFlags(0)
	t.Cleanup(func() {
		log.SetOutput(prevWriter)
		log.SetFlags(prevFlags)
	})
	return buf
}

// A clean stream reports state=clean with its real duration and no diagnosis.
func TestWatchStreamCleanEnd(t *testing.T) {
	out := captureLog(t)
	w := watchStream("Gemini", "/v1internal:streamGenerateContent", "text/event-stream", 200, 1234,
		&streamReader{chunks: [][]byte{[]byte("data: a\n\n"), []byte("data: b\n\n")}, term: io.EOF})
	if _, err := io.ReadAll(w); err != nil {
		t.Fatalf("read: %v", err)
	}
	if err := w.Close(); err != nil {
		t.Fatalf("close: %v", err)
	}
	got := out.String()
	for _, want := range []string{"stream start:", "reqBody=1234", "bytes=18", "chunks=2", "state=clean"} {
		if !strings.Contains(got, want) {
			t.Fatalf("log missing %q:\n%s", want, got)
		}
	}
	if strings.Contains(got, "stream diagnosis") {
		t.Fatalf("clean stream must not print a diagnosis:\n%s", got)
	}
}

// A truncated body reports state=broken, keeps the transport error, and points
// at the egress path when the stream died before any chunk arrived.
func TestWatchStreamBrokenBeforeFirstChunk(t *testing.T) {
	out := captureLog(t)
	w := watchStream("Gemini", "/v1internal:streamGenerateContent", "text/event-stream", 200, 42,
		&streamReader{term: errors.New("unexpected EOF")})
	if _, err := io.ReadAll(w); err == nil {
		t.Fatal("expected the transport error to surface")
	}
	got := out.String()
	for _, want := range []string{"state=broken", `err="unexpected EOF"`, "bytes=0", "stream diagnosis: body ended before any chunk"} {
		if !strings.Contains(got, want) {
			t.Fatalf("log missing %q:\n%s", want, got)
		}
	}
}

// Close alone (no read error) still emits exactly one end line.
func TestWatchStreamLogsOnce(t *testing.T) {
	out := captureLog(t)
	w := watchStream("Gemini", "/p", "text/event-stream", 200, 0,
		&streamReader{term: io.EOF})
	if err := w.Close(); err != nil {
		t.Fatalf("close: %v", err)
	}
	_ = w.Close()
	if n := strings.Count(out.String(), "stream end:"); n != 1 {
		t.Fatalf("want 1 end line, got %d:\n%s", n, out.String())
	}
}
