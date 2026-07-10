CC      ?= gcc
CFLAGS  ?= -O2 -g -Wall -Wextra
LDLIBS   = -lrdmacm -libverbs

all: kvs_server kvs_client test_hopscotch

kvs_server: server.o hopscotch.o
	$(CC) $(CFLAGS) -o $@ $^ $(LDLIBS)

kvs_client: client.o
	$(CC) $(CFLAGS) -o $@ $^ $(LDLIBS)

test_hopscotch: test_hopscotch.o hopscotch.o
	$(CC) $(CFLAGS) -o $@ $^

server.o client.o: common.h
server.o hopscotch.o test_hopscotch.o: hopscotch.h

%.o: %.c
	$(CC) $(CFLAGS) -c $<

test: test_hopscotch
	./test_hopscotch

clean:
	rm -f *.o kvs_server kvs_client test_hopscotch

.PHONY: all test clean
