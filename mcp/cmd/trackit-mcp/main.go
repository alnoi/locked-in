package main

import (
	"context"
	"flag"
	"fmt"
	"github.com/alnoi/locked-in/mcp/internal/memory"
	"github.com/alnoi/locked-in/mcp/internal/server"
	"github.com/alnoi/locked-in/mcp/internal/trackit"
	"github.com/modelcontextprotocol/go-sdk/mcp"
	"os"
	"path/filepath"
	"strings"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "TrackIt MCP:", err)
		os.Exit(1)
	}
}
func run() error {
	config, err := os.UserConfigDir()
	if err != nil {
		return fmt.Errorf("cannot locate private config directory")
	}
	base := filepath.Join(config, "trackit", "mcp")
	tokenPath := flag.String("token-file", filepath.Join(base, "token"), "Private file containing the MCP token")
	address := flag.String("server", "https://api.trackit.day", "TrackIt server URL")
	memoryPath := flag.String("memory-dir", filepath.Join(base, "profiles"), "Private local profile directory")
	flag.Parse()
	info, err := os.Lstat(*tokenPath)
	if err != nil {
		return fmt.Errorf("cannot read token file; see instruction.md")
	}
	if !info.Mode().IsRegular() || info.Mode().Perm()&0077 != 0 {
		return fmt.Errorf("token file must be a regular private file (chmod 600)")
	}
	data, err := os.ReadFile(*tokenPath)
	if err != nil {
		return fmt.Errorf("cannot read token file")
	}
	client, err := trackit.New(*address, strings.TrimSpace(string(data)))
	if err != nil {
		return err
	}
	service := server.New(client, &memory.Store{Directory: *memoryPath})
	return service.MCP.Run(context.Background(), &mcp.StdioTransport{})
}
