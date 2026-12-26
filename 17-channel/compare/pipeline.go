package main

import (
	"fmt"
	"sync"
	"sync/atomic"
	"time"
)

type Page struct {
	id   int
	body string
}

func probe() {
	ch := make(chan int, 2)
	overflow := 0
	for id := 1; id <= 5; id++ {
		select {
		case ch <- id:
		default:
			overflow++
		}
	}
	close(ch)
	accepted := 0
	for range ch {
		accepted++
	}
	fmt.Printf("probe accepted=%d overflow=%d\n", accepted, overflow)
}

func main() {
	probe()
	jobs := make(chan int, 2)
	ready := make(chan Page, 2)
	var inFlight, peak atomic.Int64
	go func() {
		for id := 1; id <= 12; id++ {
			jobs <- id
		}
		close(jobs)
	}()

	var workers sync.WaitGroup
	for i := 0; i < 2; i++ {
		workers.Add(1)
		go func() {
			defer workers.Done()
			for id := range jobs {
				page := Page{id, fmt.Sprintf("book #%d", id)}
				n := inFlight.Add(1)
				for old := peak.Load(); n > old; old = peak.Load() {
					if peak.CompareAndSwap(old, n) {
						break
					}
				}
				ready <- page
			}
		}()
	}
	go func() {
		workers.Wait()
		close(ready)
	}()

	files := make(map[string]string)
	for page := range ready {
		time.Sleep(10 * time.Millisecond)
		files[fmt.Sprintf("book-%d.txt", page.id)] = page.body
		inFlight.Add(-1)
	}
	if len(files) != 12 || peak.Load() > 5 {
		panic("pipeline invariant failed")
	}
	fmt.Printf("pipeline total=12 workers=2 cap=2 written=%d bounded=true\n", len(files))
}
