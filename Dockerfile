# Tavs game server plus the web app, as one small image.
#
# The Flutter web app is built on your machine first (./deploy.sh does it),
# so this image only needs the Dart SDK to compile the server.

FROM dart:stable AS build
WORKDIR /src
COPY packages/game_core packages/game_core
COPY packages/game_host packages/game_host
WORKDIR /src/packages/game_host
RUN dart pub get
RUN dart compile exe bin/server.dart -o /server

# Native Dart executables only need the small runtime the dart image provides.
FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /server /app/server
COPY app/build/web /app/web
ENV WEB_ROOT=/app/web PORT=8080
EXPOSE 8080
CMD ["/app/server"]
