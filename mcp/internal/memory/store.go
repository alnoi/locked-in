package memory

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"github.com/google/uuid"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type Estimate struct {
	Kind     string `json:"kind"`
	Minutes  int    `json:"minutes"`
	Samples  int    `json:"samples"`
	Evidence string `json:"evidence"`
}
type Profile struct {
	Revision      int            `json:"revision"`
	UpdatedAt     time.Time      `json:"updatedAt"`
	Preferences   string         `json:"preferences"`
	Routines      []string       `json:"routines"`
	TagPriorities map[string]int `json:"tagPriorities"`
	Estimates     []Estimate     `json:"estimates"`
	Lessons       []string       `json:"lessons"`
}
type Store struct {
	Directory string
	mu        sync.Mutex
}

var ErrInvalid = errors.New("memory_invalid: Keep a compact profile: at most 20 routines, 20 lessons, 40 estimates, 100 tag priorities, and 16 KiB total. Estimates need evidence; do not store logs or secrets.")
var ErrConflict = errors.New("memory_conflict: Memory changed. Read the latest profile before updating it.")

func (s *Store) path(source, user string) string {
	hash := sha256.Sum256([]byte(source + "\x00" + user))
	return filepath.Join(s.Directory, hex.EncodeToString(hash[:])+".json")
}
func (s *Store) Read(source, user string) (Profile, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	lock, err := s.lock(source, user)
	if err != nil {
		return Profile{}, err
	}
	defer lock.Close()
	return s.read(s.path(source, user))
}
func (s *Store) read(path string) (Profile, error) {
	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return Profile{Routines: []string{}, TagPriorities: map[string]int{}, Estimates: []Estimate{}, Lessons: []string{}}, nil
	}
	if err != nil {
		return Profile{}, err
	}
	if len(data) > 16<<10 {
		return Profile{}, ErrInvalid
	}
	var value Profile
	if err := json.Unmarshal(data, &value); err != nil {
		return value, err
	}
	return value, nil
}
func (s *Store) Update(source, user string, value Profile, expected int) (Profile, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	lock, err := s.lock(source, user)
	if err != nil {
		return Profile{}, err
	}
	defer lock.Close()
	current, err := s.read(s.path(source, user))
	if err != nil {
		return Profile{}, err
	}
	if current.Revision != expected {
		return Profile{}, ErrConflict
	}
	if len(value.Preferences) > 4000 || len(value.Routines) > 20 || len(value.Lessons) > 20 || len(value.Estimates) > 40 || len(value.TagPriorities) > 100 {
		return Profile{}, ErrInvalid
	}
	for _, note := range append(append([]string{}, value.Routines...), value.Lessons...) {
		if len(note) > 500 {
			return Profile{}, ErrInvalid
		}
	}
	for id, priority := range value.TagPriorities {
		if _, err := uuid.Parse(id); err != nil {
			return Profile{}, ErrInvalid
		}
		if priority < 1 || priority > 5 {
			return Profile{}, ErrInvalid
		}
	}
	for _, estimate := range value.Estimates {
		if strings.TrimSpace(estimate.Kind) == "" || estimate.Minutes < 1 || estimate.Minutes > 10080 || estimate.Samples < 1 || strings.TrimSpace(estimate.Evidence) == "" || len(estimate.Evidence) > 500 || len(estimate.Kind) > 120 {
			return Profile{}, ErrInvalid
		}
	}
	value.Revision = current.Revision + 1
	value.UpdatedAt = time.Now().UTC()
	data, err := json.MarshalIndent(value, "", "  ")
	if err != nil {
		return Profile{}, err
	}
	if len(data) > 16<<10 {
		return Profile{}, ErrInvalid
	}
	if err := os.MkdirAll(s.Directory, 0700); err != nil {
		return Profile{}, err
	}
	file, err := os.CreateTemp(s.Directory, ".profile-*")
	if err != nil {
		return Profile{}, err
	}
	defer os.Remove(file.Name())
	if err := file.Chmod(0600); err != nil {
		file.Close()
		return Profile{}, err
	}
	if _, err := file.Write(data); err != nil {
		file.Close()
		return Profile{}, err
	}
	if err := file.Sync(); err != nil {
		file.Close()
		return Profile{}, err
	}
	if err := file.Close(); err != nil {
		return Profile{}, err
	}
	if err := os.Rename(file.Name(), s.path(source, user)); err != nil {
		return Profile{}, err
	}
	return value, nil
}
