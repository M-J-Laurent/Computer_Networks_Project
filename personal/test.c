#include <stdio.h>
#include <string.h>

void extractTokens(char* msg, char* a, char* b, char* c) {
        a[0] = b[0] = c[0] = '\0';
        sscanf(msg, "%s %s %99[^\r\n]", a, b, c);
    }

int main() {
    char buffer[100] = "Rply_listUsr cerpa,kryptic,raph\r\n";
    char t1[30], t2[30], t3[100];
    extractTokens(buffer, t1, t2, t3);
    printf("Token 1: %s\n", t1);
    printf("Token 2: %s\n", t2);
    printf("Token 3: %s\n", t3);
    return 0;
}