FROM nginx:stable-alpine3.24-perl
RUN groupadd --system app && useradd --system --gid app --no-create-home app
COPY index.html /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
USER app
EXPOSE 8080