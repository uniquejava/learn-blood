package main

import (
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"strconv"
	"sync"
	"time"
)

const count = 16

type Book struct {
	ID    int    `json:"id"`
	Title string `json:"title"`
}

func serve(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Connection", "close")
	id, err := strconv.Atoi(r.PathValue("id"))
	if err != nil || id < 0 {
		http.NotFound(w, r)
		return
	}
	time.Sleep(25 * time.Millisecond)
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(Book{id, fmt.Sprintf("Book #%d", id)})
}

func fetch(client *http.Client, base string, id int) Book {
	response, err := client.Get(fmt.Sprintf("%s/books/%d", base, id))
	if err != nil {
		panic(err)
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		panic(response.Status)
	}
	var book Book
	if err := json.NewDecoder(response.Body).Decode(&book); err != nil {
		panic(err)
	}
	return book
}

func report(mode string, books []Book) {
	if len(books) != count {
		panic(mode)
	}
	for i, book := range books {
		if book.ID != i+1 || book.Title != fmt.Sprintf("Book #%d", i+1) {
			panic(book)
		}
	}
	fmt.Printf("%s count=%d first=%s last=%s\n", mode, len(books), books[0].Title, books[len(books)-1].Title)
}

func main() {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		panic(err)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /books/{id}", serve)
	server := &http.Server{Handler: mux, ReadHeaderTimeout: 5 * time.Second}
	go func() {
		if err := server.Serve(listener); err != http.ErrServerClosed {
			panic(err)
		}
	}()
	defer server.Close()
	client := &http.Client{Timeout: 5 * time.Second}
	base := "http://" + listener.Addr().String()

	serial := make([]Book, count)
	for i := range serial {
		serial[i] = fetch(client, base, i+1)
	}
	report("serial", serial)

	// Fan in completions from net/http, retaining the original request indices.
	type result struct {
		index int
		book  Book
	}
	done := make(chan result, count)
	batch := make([]Book, count)
	for i := range batch {
		go func() { done <- result{i, fetch(client, base, i+1)} }()
	}
	for range batch {
		r := <-done
		batch[r.index] = r.book
	}
	report("reactor", batch)

	tasks := make([]Book, count)
	var wg sync.WaitGroup
	for i := range tasks {
		wg.Add(1)
		go func() {
			defer wg.Done()
			tasks[i] = fetch(client, base, i+1)
		}()
	}
	wg.Wait()
	report("tasks", tasks)
}
