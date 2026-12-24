# nginx без прав root слушает 8080. Адрес API подставляется при запуске из переменной API_HOST
FROM nginxinc/nginx-unprivileged:alpine
ENV API_HOST=api:8000
COPY default.conf.template /etc/nginx/templates/default.conf.template
COPY index.html /usr/share/nginx/html/index.html
EXPOSE 8080
