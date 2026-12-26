package main

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"
)

type mirror struct {
	name    string
	delayMS int
	ok      bool
}

type result struct {
	index int
	body  string
	err   error
}

func race(primary, backup mirror, firstSuccess bool) (string, error) {
	ctx, cancel := context.WithCancel(context.Background())
	results := make(chan result, 2)
	var workers sync.WaitGroup
	defer workers.Wait()
	defer cancel()

	for i, spec := range []mirror{primary, backup} {
		workers.Add(1)
		go func(index int, m mirror) {
			defer workers.Done()
			select {
			case <-ctx.Done():
				return
			case <-time.After(time.Duration(m.delayMS) * time.Millisecond):
				if m.ok {
					results <- result{index: index, body: "from-" + m.name}
				} else {
					results <- result{index: index, err: fmt.Errorf("%s unavailable", m.name)}
				}
			}
		}(i, spec)
	}

	first := <-results
	if !firstSuccess || first.err == nil {
		return first.body, first.err
	}
	second := <-results
	if second.err != nil && first.index == 0 {
		return "", first.err
	}
	return second.body, second.err
}

func download(files map[string]string, path string, chunks, delayMS, timeoutMS int) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), time.Duration(timeoutMS)*time.Millisecond)
	defer cancel()
	part := path + ".part"
	defer delete(files, part)

	var body strings.Builder
	for i := 1; i <= chunks; i++ {
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case <-time.After(time.Duration(delayMS) * time.Millisecond):
			fmt.Fprintf(&body, "chunk-%d\n", i)
			files[part] = body.String()
		}
	}
	if err := ctx.Err(); err != nil {
		return "", err
	}
	files[path] = body.String()
	return files[path], nil
}

func main() {
	winner, err := race(mirror{"primary", 80, true}, mirror{"backup", 10, true}, false)
	if err != nil {
		panic(err)
	}
	fmt.Println("race winner=" + winner)
	winner, err = race(mirror{"primary", 5, false}, mirror{"backup", 25, true}, true)
	if err != nil {
		panic(err)
	}
	fmt.Println("race_ok winner=" + winner)

	files := make(map[string]string)
	if _, err := download(files, "slow.txt", 4, 30, 45); !errors.Is(err, context.DeadlineExceeded) {
		panic("expected timeout")
	}
	fmt.Printf("timeout status=timed_out clean=%t\n", len(files) == 0)
	body, err := download(files, "fast.txt", 3, 5, 200)
	if err != nil {
		panic(err)
	}
	_, staged := files["fast.txt.part"]
	fmt.Printf("complete status=ok lines=%d clean=%t\n", strings.Count(body, "\n"), files["fast.txt"] == body && !staged)
}
