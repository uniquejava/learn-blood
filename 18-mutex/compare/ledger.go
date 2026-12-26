package main

import (
	"fmt"
	"sync"
)

type Account struct {
	balance int
	log     []int
}

func (a *Account) withdraw(amount int) bool {
	if a.balance < amount {
		return false
	}
	a.balance -= amount
	a.log = append(a.log, amount)
	return true
}

func (a *Account) report(label string, succeeded, total int) {
	fmt.Printf("%s succeeded=%d rejected=%d balance=%d entries=%d\n",
		label, succeeded, total-succeeded, a.balance, len(a.log))
}

func runClients(amounts []int, withdraw func(int) bool) int {
	results := make(chan bool, len(amounts))
	for _, amount := range amounts {
		go func(n int) {
			results <- withdraw(n)
		}(amount)
	}
	succeeded := 0
	for range amounts {
		if <-results {
			succeeded++
		}
	}
	return succeeded
}

func runMutex(label string, amounts []int) {
	account := Account{balance: 100}
	var mu sync.Mutex
	succeeded := runClients(amounts, func(amount int) bool {
		mu.Lock()
		defer mu.Unlock()
		return account.withdraw(amount)
	})
	account.report(label, succeeded, len(amounts))
}

type TransferReq struct {
	amount int
	reply  chan bool
}

func runActor(label string, amounts []int) {
	requests := make(chan TransferReq, 1)
	done := make(chan Account)
	go func() {
		account := Account{balance: 100}
		for req := range requests {
			req.reply <- account.withdraw(req.amount)
		}
		done <- account
	}()
	succeeded := runClients(amounts, func(amount int) bool {
		reply := make(chan bool, 1)
		requests <- TransferReq{amount, reply}
		return <-reply
	})
	close(requests)
	account := <-done
	account.report(label, succeeded, len(amounts))
}

func main() {
	two := []int{80, 80}
	ten := []int{20, 20, 20, 20, 20, 20, 20, 20, 20, 20}
	runMutex("mutex_two", two)
	runActor("actor_two", two)
	runMutex("mutex_ten", ten)
	runActor("actor_ten", ten)
}
