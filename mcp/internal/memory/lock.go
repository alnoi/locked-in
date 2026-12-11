package memory

import (
	"os"
	"syscall"
)

func (s *Store) lock(source, user string) (*os.File, error) {
	if err := os.MkdirAll(s.Directory, 0700); err != nil {
		return nil, err
	}
	file, err := os.OpenFile(s.path(source, user)+".lock", os.O_CREATE|os.O_RDWR, 0600)
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(file.Fd()), syscall.LOCK_EX); err != nil {
		file.Close()
		return nil, err
	}
	return file, nil
}
